import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/domain/models/bill_scan.dart';
import 'package:nuskha_pms/domain/models/supplier_account.dart';
import 'package:nuskha_pms/domain/services/bill_reading_merge.dart';
import 'package:nuskha_pms/domain/services/distributor_match.dart';
import 'package:nuskha_pms/domain/services/ocr_text.dart';
import 'package:nuskha_pms/domain/services/photo_clean.dart';
import 'package:nuskha_pms/domain/services/supplier_bill_parser.dart';

/// A bill table read as separate pieces per column, photographed turned by
/// [degrees] (rows run uphill to the right).
OcrPage table(double degrees) {
  final slope = math.tan(degrees * math.pi / 180);
  const rows = [
    ['TELMIKIND BETA 25MG', 'TB7752', '11/27', '4', '136.12', '103.81'],
    ['NEOSPRIN EYE OINT', 'NS4344', '06/28', '2', '149.00', '114.88'],
    ['ACORTIL SYP 100ML', 'AC0310', '03/28', '3', '42.24', '33.80'],
    ['GLYCOMET SR 500MG', 'GL8009', '05/28', '10', '31.40', '23.53'],
    ['FLAGYL 400 TAB', 'FG0048', '08/27', '5', '24.10', '18.27'],
  ];
  const xs = [100.0, 700.0, 950.0, 1150.0, 1350.0, 1600.0];
  const widths = [420.0, 140.0, 110.0, 40.0, 120.0, 120.0];
  return OcrPage([
    for (var r = 0; r < rows.length; r++)
      for (var c = 0; c < xs.length; c++)
        () {
          final cx = xs[c] + widths[c] / 2;
          final cy = 300 + r * 46 - cx * slope; // uphill: further right is higher
          final h = 28 + widths[c] * slope.abs(); // a turned line's box is taller
          return OcrLine(rows[r][c], left: xs[c], right: xs[c] + widths[c], top: cy - h / 2, bottom: cy + h / 2);
        }(),
  ]);
}

BillDraftLine line(String name,
        {String batch = '', int? month, int? year, num packs = 0, int rate = 0, int mrp = 0, String? id}) =>
    BillDraftLine(
        rawText: name,
        medicineName: name,
        medicineId: id,
        batchNumber: batch,
        expiryMonth: month,
        expiryYear: year,
        packs: packs,
        ratePaise: rate,
        mrpPaise: mrp);

void main() {
  /// A whole distributor bill (header, table, footer) as text pieces with
  /// positions, lying [degrees] turned (rows run uphill to the right) and,
  /// optionally, upside down — as ML Kit reads a photo taken the wrong way up:
  /// every piece's text correct, its position turned half a turn.
  OcrPage ankurBill({double degrees = 0, bool upsideDown = false}) {
    final slope = math.tan(degrees * math.pi / 180);
    OcrLine piece(String text, double left, double width, double y, {double height = 24}) {
      final cx = left + width / 2;
      final cy = y - cx * slope;
      final h = height + width * slope.abs();
      return OcrLine(text, left: left, right: left + width, top: cy - h / 2, bottom: cy + h / 2);
    }

    const cols = [60.0, 380.0, 500.0, 640.0, 760.0, 900.0, 990.0, 1080.0, 1180.0, 1290.0, 1400.0];
    const w = [300.0, 100.0, 120.0, 100.0, 130.0, 70.0, 70.0, 80.0, 90.0, 100.0, 100.0];
    List<OcrLine> row(List<String> cells, double y) => [for (var i = 0; i < cells.length; i++) piece(cells[i], cols[i], w[i], y)];
    final lines = [
      piece('ANKUR DISTRIBUTORS', 60, 520, 60, height: 52),
      piece('TAX INVOICE', 1250, 220, 60),
      piece('GSTIN: 23AAMFA4233F1ZV   D.L. No.: 20/B1965/96', 60, 800, 120),
      piece('Invoice No: AD/118', 1100, 300, 120),
      piece('Date: 14/11/2026', 1100, 300, 150),
      piece('M/s YASH MEDICAL, NAPIER TOWN, JABALPUR', 60, 700, 190),
      ...row(['Product', 'HSN', 'Batch', 'Free', 'Qty', 'Exp', 'SGST', 'CGST', 'Rate', 'MRP', 'Amount'], 260),
      ...row(['BRIKUFF LS JR SYP', '300490', 'BRK26001', '0', '10.0+3.0', '07/27', '2.50', '2.50', '49.92', '65.53', '499.20'], 310),
      ...row(['PROXIM 500 TAB', '300490', 'PX7788', '0', '6.0+0.0', '09/27', '2.50', '2.50', '81.40', '110.00', '488.40'], 360),
      ...row(['NEKTRO COLD TAB', '300490', 'NK2210', '0', '12.0+2.0', '03/28', '2.50', '2.50', '18.60', '25.00', '223.20'], 410),
      piece('Net Amount', 1000, 200, 500),
      piece('1,210.60', 1250, 150, 500),
    ];
    final page = OcrPage(lines);
    return upsideDown ? page.turned180() : page;
  }

  group('a real distributor bill, however the photo was taken', () {
    void expectAnkur(BillDraft d) {
      expect(d.supplierName, 'Ankur Distributors');
      expect(d.supplierGstin, '23AAMFA4233F1ZV');
      expect(d.invoiceNumber, 'AD/118');
      expect(d.supplierDrugLicence, '20/B1965/96', reason: 'the licence stops before the next label');
      expect(d.invoiceDate, DateTime(2026, 11, 14));
      expect(d.lines.map((l) => l.medicineName), ['BRIKUFF LS JR SYP', 'PROXIM 500 TAB', 'NEKTRO COLD TAB'],
          reason: 'the HSN code after a name is not part of it');
      expect(d.lines, hasLength(3));
      final brikuff = d.lines.first;
      expect(brikuff.batchNumber, 'BRK26001');
      expect((brikuff.packs, brikuff.freePacks), (10, 3), reason: '"10.0+3.0" is 10 and 3 free');
      expect((brikuff.ratePaise, brikuff.mrpPaise), (4992, 6553));
      expect((brikuff.expiryMonth, brikuff.expiryYear), (7, 2027));
      final proxim = d.lines[1];
      expect((proxim.batchNumber, proxim.packs, proxim.ratePaise, proxim.mrpPaise), ('PX7788', 6, 8140, 11000));
      final nektro = d.lines[2];
      expect((nektro.batchNumber, nektro.packs, nektro.freePacks), ('NK2210', 12, 2));
    }

    for (final degrees in [0.0, 6.0, -12.0]) {
      test('upright, turned $degrees°', () {
        expectAnkur(SupplierBillParser.parse(ankurBill(degrees: degrees), const []));
      });
      test('upside down, turned $degrees°', () {
        expectAnkur(SupplierBillParser.parse(ankurBill(degrees: degrees, upsideDown: true), const []));
      });
    }

    test('the supplier is never a total or a footer line', () {
      final d = SupplierBillParser.parse(ankurBill(upsideDown: true), const []);
      expect(d.supplierName, isNot(contains('Net')));
    });

    test('a photo is judged upside down from its reading, and an upright one is left alone', () {
      expect(
          SupplierBillParser.readingScore(ankurBill(upsideDown: true), upsideDown: true),
          greaterThan(SupplierBillParser.readingScore(ankurBill(upsideDown: true))));
      expect(
          SupplierBillParser.readingScore(ankurBill()),
          greaterThan(SupplierBillParser.readingScore(ankurBill(), upsideDown: true)));
    });

    test('the text reader\'s own angles tell an upside-down page', () {
      final lines = [for (final l in ankurBill().lines) OcrLine(l.text, left: l.left, right: l.right, top: l.top, bottom: l.bottom, angle: 179)];
      expect(OcrPage(lines).looksUpsideDown, isTrue);
      expect(OcrPage([for (final l in lines) OcrLine(l.text, left: l.left, right: l.right, top: l.top, bottom: l.bottom, angle: 3)]).looksUpsideDown, isFalse);
      expect(ankurBill().looksUpsideDown, isFalse, reason: 'no angles reported');
    });

    test('turning twice by half a turn gives the page back (up to where its corner is)', () {
      final page = ankurBill(degrees: 4);
      final back = page.turned180().turned180();
      final dx = back.lines.first.left - page.lines.first.left, dy = back.lines.first.top - page.lines.first.top;
      for (var i = 0; i < page.lines.length; i++) {
        expect(back.lines[i].left - page.lines[i].left, closeTo(dx, 0.001));
        expect(back.lines[i].top - page.lines[i].top, closeTo(dy, 0.001));
        expect(back.lines[i].text, page.lines[i].text);
      }
    });
  });

  /// A one-item bill like the one in the second screen recording (Shree
  /// Vallabh Sudha Sadan address block, licence and phone at the top, one
  /// item, totals and signature at the foot) — with one line, which way up
  /// it reads best can't decide it; where the header sits does.
  OcrPage oneItemBill({bool upsideDown = false}) {
    OcrLine l(String text, double left, double width, double y) =>
        OcrLine(text, left: left, right: left + width, top: y, bottom: y + 22);
    final page = OcrPage([
      l('SHREE GANESH DISTRIBUTORS', 60, 520, 40),
      l('13,14 SHREE VALLABH SUDHA SADAN, NAPIER TOWN 23-MADHYA PRADESH', 60, 900, 80),
      l('Phone : 9826543210', 60, 400, 110),
      l('D.L. No. 20B/6818/47/2025, 21B/6817/47/2025', 60, 700, 140),
      l('GSTIN : 23BLSPP7605F1ZW', 60, 500, 170),
      l('Invoice No: SG-2231', 1100, 300, 110),
      l('Date: 26/11/2026', 1100, 300, 140),
      l('Product Name', 60, 300, 230), l('Pack', 380, 80, 230), l('Batch', 500, 120, 230), l('Exp', 650, 80, 230),
      l('Qty', 760, 60, 230), l('Rate', 900, 80, 230), l('MRP', 1020, 80, 230), l('Amount', 1140, 120, 230),
      l('ECHOBID-D 10S', 60, 300, 280), l('10S', 380, 80, 280), l('52601085C', 500, 120, 280), l('12/27', 650, 80, 280),
      l('5+1', 760, 60, 280), l('60.71', 900, 80, 280), l('79.68', 1020, 80, 280), l('303.55', 1140, 120, 280),
      l('Net Amount', 900, 200, 600), l('303.55', 1140, 120, 600),
      l('Goods once sold will not be taken back. Subject to Jabalpur jurisdiction', 60, 900, 640),
      l('Authorised Signatory', 1000, 260, 700),
    ]);
    return upsideDown ? page.turned180() : page;
  }

  group('a one-item bill photographed upside down (second recording)', () {
    test('is told upside down from where its header and foot are, and read right', () {
      expect(SupplierBillParser.isUpsideDown(oneItemBill()), isFalse);
      expect(SupplierBillParser.isUpsideDown(oneItemBill(upsideDown: true)), isTrue);
      for (final upsideDown in [false, true]) {
        final d = SupplierBillParser.parse(oneItemBill(upsideDown: upsideDown), const [], ownName: 'Yash Medical');
        expect(d.supplierName, 'Shree Ganesh Distributors', reason: 'upside down: $upsideDown');
        expect(d.invoiceNumber, 'SG-2231');
        expect(d.invoiceDate, DateTime(2026, 11, 26));
        expect(d.billTotalPaise, 30355);
        expect(d.lines, hasLength(1), reason: 'the address and licence line is not a medicine');
        final line = d.lines.single;
        expect((line.batchNumber, line.packs, line.freePacks), ('52601085C', 5, 1));
        expect((line.ratePaise, line.mrpPaise), (6071, 7968));
        expect((line.expiryMonth, line.expiryYear), (12, 2027));
      }
    });

    test('even when no item can be read, the header above the foot tells which way up', () {
      final onlyHeadAndFoot = OcrPage([
        for (final l in oneItemBill().lines)
          if (!RegExp(r'^(ECHOBID|10S|52601085C|12/27|5\+1|60\.71|79\.68)').hasMatch(l.text)) l,
      ]);
      expect(SupplierBillParser.layoutScore(onlyHeadAndFoot), greaterThan(0.3));
      expect(SupplierBillParser.layoutScore(onlyHeadAndFoot.turned180()), lessThan(-0.3));
      expect(SupplierBillParser.isUpsideDown(onlyHeadAndFoot), isFalse);
      expect(SupplierBillParser.isUpsideDown(onlyHeadAndFoot.turned180()), isTrue);
    });

    test('the address, licence or phone line is never a medicine', () {
      final d = SupplierBillParser.parse(
          OcrPage.fromText('''
APIER TOWN 23-MADHYA PRADESH  D.L. No. 20B/6818/47/2025  07/2026  5  60.00  80.00
Phone: 9826543210  208/6818IA  07/2026  2  10.00  14.00
PIN CODE 482001  AB1234  07/2026  3  10.00  14.00
1  XYZOCIN 250 TAB  XZ7781  08/27  6  80.00  58.00'''),
          const []);
      expect(d.lines.map((l) => l.batchNumber), ['XZ7781']);
    });

    test('a "total" far beyond what the lines add up to is dropped, not shown as ₹71 lakh', () {
      final d = SupplierBillParser.parse(
          OcrPage.fromText('''
VANDANA MEDICAL
1  XYZOCIN 250 TAB  XZ7781  08/27  6  80.00  58.00
2  ABCMOL 650 TAB  AB1234  09/27  2  40.00  30.00
TOTAL  A/C 71976020.07  7197602.07'''),
          const []);
      expect(d.billTotalPaise, isNull);
      final ok = SupplierBillParser.parse(
          OcrPage.fromText('''
VANDANA MEDICAL
1  XYZOCIN 250 TAB  XZ7781  08/27  6  80.00  58.00
GRAND TOTAL  365.40'''),
          const []);
      expect(ok.billTotalPaise, 36540);
    });

    test('a phone number or long code on an item row is never its price', () {
      final line = SupplierBillParser.parse(
              OcrPage.fromText('1  XYZOCIN 250 TAB  XZ7781  08/27  6  9826543210  80.00  58.00  348.00'), const [])
          .lines
          .single;
      expect((line.packs, line.mrpPaise, line.ratePaise), (6, 8000, 5800));
    });
  });

  group('rows of a turned photo', () {
    for (final degrees in [0.0, 3.0, -5.0, 8.0]) {
      test('$degrees° keeps each medicine with its own figures', () {
        final rows = table(degrees).rows();
        expect(rows, hasLength(5));
        expect(rows[0], startsWith('TELMIKIND BETA 25MG  TB7752  11/27  4  136.12  103.81'));
        expect(rows[4], 'FLAGYL 400 TAB  FG0048  08/27  5  24.10  18.27');
      });
    }

    test('a small piece on a turned page (a dot, a tick) is handled', () {
      final page = OcrPage([
        ...table(6).lines,
        const OcrLine('.', left: 50, right: 54, top: 300, bottom: 304),
      ]);
      expect(page.rows().where((r) => r.contains('FLAGYL')).single, contains('18.27'));
    });

    test('a level page is left exactly as it was read', () {
      const page = OcrPage([
        OcrLine('A', left: 0, right: 10, top: 0, bottom: 10),
        OcrLine('B', left: 20, right: 30, top: 1, bottom: 11),
      ]);
      expect(page.rows(), ['A  B']);
    });
  });

  group('combining two readings of one bill', () {
    test('fills what one reading missed from the other, never inventing', () {
      final plain = BillDraft(supplierName: 'Apna Medical Agency', lines: [
        line('TELMIKIND BETA', batch: 'TB7752', month: 11, year: 2027, packs: 4, rate: 10381),
        line('ACORTIL SYP', batch: 'ACO310', packs: 3, rate: 3380, mrp: 4224),
      ]);
      final cleaned = BillDraft(invoiceNumber: 'GCC010774', billTotalPaise: 132753, lines: [
        line('TELMIKIND BETA', batch: 'TB7752', month: 11, year: 2027, packs: 4, rate: 10381, mrp: 13612),
        line('ACORTIL SYP', batch: 'AC0310', month: 3, year: 2028, packs: 3, rate: 3380, mrp: 4224),
        line('GLYCOMET SR', batch: 'GL8009', month: 5, year: 2028, packs: 10, rate: 2353, mrp: 3140),
      ]);
      final both = combineBillReadings([plain, cleaned]);
      expect(both.supplierName, 'Apna Medical Agency');
      expect(both.invoiceNumber, 'GCC010774');
      expect(both.billTotalPaise, 132753);
      expect(both.lines, hasLength(3), reason: 'ACO310 and AC0310 are the same batch, read two ways');
      final telmi = both.lines.firstWhere((l) => l.medicineName.startsWith('TELMI'));
      expect((telmi.ratePaise, telmi.mrpPaise), (10381, 13612));
      final acortil = both.lines.firstWhere((l) => l.medicineName.startsWith('ACORTIL'));
      expect((acortil.expiryMonth, acortil.expiryYear), (3, 2028));
    });

    test('where the readings disagree, the field is left for the pharmacist', () {
      final a = BillDraft(lines: [line('TELMIKIND', batch: 'TB7752', packs: 4, rate: 10381, mrp: 13612)]);
      final b = BillDraft(lines: [line('TELMIKIND', batch: 'TB7752', packs: 1, rate: 10381, mrp: 18612)]);
      final both = combineBillReadings([a, b]).lines.single;
      expect(both.packs, 0, reason: '4 or 1 — not guessed');
      expect(both.ratePaise, 10381, reason: 'both read the same rate');
      expect(both.mrpPaise, 0, reason: '136.12 or 186.12 — not guessed');
    });

    test('a pair of prices that makes sense beats one that does not', () {
      final a = BillDraft(lines: [line('FLAGYL', batch: 'FG0048', packs: 5, rate: 2410, mrp: 2700)]);
      final b = BillDraft(lines: [line('FLAGYL', batch: 'FG0048', packs: 5, rate: 1827, mrp: 2410)]);
      // 24.10 → 27.00 is under 11%, 18.27 → 24.10 is 24%: both "make sense".
      // Both sensible but different: both left blank rather than picking one.
      final both = combineBillReadings([a, b]).lines.single;
      expect((both.ratePaise, both.mrpPaise), (0, 0));

      final c = BillDraft(lines: [line('ECOSPRIN', batch: 'Z019', packs: 6, rate: 412)]);
      final d = BillDraft(lines: [line('ECOSPRIN', batch: 'Z019', packs: 6, rate: 412, mrp: 2472)]);
      expect(combineBillReadings([c, d]).lines.single.mrpPaise, 0,
          reason: '24.72 is the line amount (6 × 4.12), not an MRP');
    });

    test('a generic bought at a big margin is not mistaken for a misread', () {
      final a = BillDraft(lines: [line('PARACETAMOL 500', batch: 'G1', packs: 10, rate: 600, mrp: 2500)]);
      final b = BillDraft(lines: [line('PARACETAMOL 500', batch: 'G1', packs: 10, rate: 600)]);
      final both = combineBillReadings([a, b]).lines.single;
      expect((both.ratePaise, both.mrpPaise), (600, 2500));
    });

    test('a row only one reading saw is added only when it is clearly an item', () {
      final a = BillDraft(lines: [line('DOLO 650', batch: 'D123', month: 1, year: 2028, packs: 2, rate: 2400, mrp: 3200)]);
      final b = BillDraft(lines: [
        line('DOLO 650', batch: 'D123', month: 1, year: 2028, packs: 2),
        line('PAN 40', batch: 'P77', month: 4, year: 2028, packs: 3),
        line('JUNK ROW'),
      ]);
      expect(combineBillReadings([a, b]).lines.map((l) => l.medicineName), ['DOLO 650', 'PAN 40']);
    });

    test('one reading, or none, comes back as it is', () {
      final a = BillDraft(supplierName: 'X', lines: [line('DOLO 650', batch: 'D1', packs: 1)]);
      expect(combineBillReadings([a]), same(a));
      expect(combineBillReadings([a, const BillDraft()]), same(a));
      expect(combineBillReadings([]).lines, isEmpty);
    });
  });

  test('a shadow across the bill is evened out and print stays dark', () {
    const w = 200, h = 100;
    final gray = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final paper = 60 + (x * 180 ~/ w); // dark on the left, bright on the right
        final ink = (y ~/ 10).isOdd && x % 7 < 3; // stripes of "print"
        gray[y * w + x] = ink ? paper ~/ 3 : paper;
      }
    }
    final out = flattenLighting(gray, w, h);
    int at(int x, int y) => out[y * w + x];
    expect(at(10, 5), greaterThan(225), reason: 'paper in the shadow is white');
    expect(at(190, 5), greaterThan(225), reason: 'paper in the light is white');
    expect(at(14, 15), lessThan(80), reason: 'print in the shadow is dark');
    expect(at(189, 15), lessThan(80), reason: 'print in the light is dark');
  });

  group('which known distributor a bill is from', () {
    Distributor d(String name, {String gstin = ''}) =>
        Distributor(id: Distributor.idFor(name), storeId: 's', name: name, gstin: gstin, createdAt: DateTime(2026));
    final list = [
      d('Apna Medical Agency', gstin: '23ABZPA1234C1Z5'),
      d('Shree Ganesh Pharma'),
      d('Medical Agency'), // says nothing on its own
    ];

    test('by GSTIN, exactly', () {
      expect(matchDistributor(gstin: '23abzpa1234c1z5', supplierName: '', ocrText: '', distributors: list)?.name,
          'Apna Medical Agency');
    });

    test('by the full name anywhere on the bill', () {
      expect(
          matchDistributor(
                  gstin: '', supplierName: 'Tax Invoice', ocrText: 'TAX INVOICE\nSHREE GANESH  PHARMA.\nJABALPUR', distributors: list)
              ?.name,
          'Shree Ganesh Pharma');
    });

    test('by a name read a letter off', () {
      expect(matchDistributor(gstin: '', supplierName: 'Apna Medlcal Agencv', ocrText: '', distributors: list)?.name,
          'Apna Medical Agency');
    });

    test('a new distributor, or a name that only says "Medical Agency", matches nothing', () {
      expect(matchDistributor(gstin: '', supplierName: 'Om Sai Distributors', ocrText: 'OM SAI', distributors: list), isNull);
      expect(
          matchDistributor(gstin: '', supplierName: '', ocrText: 'RAJ MEDICAL AGENCY JABALPUR', distributors: list), isNull);
    });
  });
}
