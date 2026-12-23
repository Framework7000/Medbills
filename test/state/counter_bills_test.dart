import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/data/local_pharmacy_repository.dart';
import 'package:nuskha_pms/data/pharmacy_repository.dart' show Actor;
import 'package:nuskha_pms/domain/models/app_user.dart';
import 'package:nuskha_pms/domain/models/batch.dart';
import 'package:nuskha_pms/domain/models/customer_credit.dart';
import 'package:nuskha_pms/domain/models/medicine.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart';
import 'package:nuskha_pms/domain/services/batch_correction.dart';
import 'package:nuskha_pms/domain/services/loose_return.dart';
import 'package:nuskha_pms/domain/services/stock_summary.dart';
import 'package:nuskha_pms/platform/device_notes.dart';
import 'package:nuskha_pms/platform/device_notes_io.dart';
import 'package:nuskha_pms/state/cart.dart';
import 'package:nuskha_pms/state/counter_bills.dart';

import '../support/fixtures.dart';

/// A disk that never answers.
class _StuckNotes implements DeviceNotes {
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> write(String key, String? text) => Completer<void>().future;
}

/// A disk that takes its time, counting what was really written.
class _SlowNotes extends MemoryNotes {
  int writes = 0;
  @override
  Future<void> write(String key, String? text) async {
    writes++;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return super.write(key, text);
  }
}

void main() {
  final dolo = medicine('dolo');
  final pan = medicine('pan', name: 'Pan 40', unitsPerPack: 10);
  Batch doloBatch({int mrp = 3000}) => batch('dolo', 'D1', expiry: DateTime(2028), mrpPaise: mrp);
  Batch panBatch({int mrp = 2000}) => batch('pan', 'P1', expiry: DateTime(2028), mrpPaise: mrp);
  Map<String, StockSummary> stock({int dolo_ = 3000, int pan_ = 2000}) =>
      StockSummary.index([dolo, pan], [doloBatch(mrp: dolo_), panBatch(mrp: pan_)], DateTime(2026, 12, 23));
  final doloId = doloBatch().id, panId = panBatch().id;

  CartNotifier counter() {
    final cart = CartNotifier();
    addTearDown(cart.dispose);
    return cart;
  }

  /// The counter opened anew with the notes the last one left.
  Future<CartNotifier> reopened(DeviceNotes notes) async {
    final cart = CartNotifier();
    addTearDown(cart.dispose);
    await keepBill(cart, KeptNote(notes, 'bill'));
    return cart;
  }

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

  group('A bill kept on the device', () {
    test('comes back exactly as it was, with its record id', () {
      final cart = counter()
        ..addMedicine(dolo, [doloBatch()], 20)
        ..addMedicine(pan, [panBatch()], 10)
        ..setLineRate(0, 2500)
        ..setBillDiscount(300)
        ..setPaymentMode(PaymentMode.split)
        ..setCashPart(1000)
        ..setCustomer(name: 'Ramesh', phone: '98765 43210')
        ..addReturn(LooseReturn.line(medicine: pan, batch: panBatch(), units: 5));
      final bill = cart.bill.copyWith(saleId: 'sale-1');
      final back = CartState.fromMap(jsonDecode(jsonEncode(bill.toMap())) as Map<String, dynamic>);
      expect(back.toMap(), bill.toMap());
      expect(back.toPayPaise, bill.toPayPaise);
      expect(back.saleId, 'sale-1');
      expect(back.lines.first.expiryDate, bill.lines.first.expiryDate);
      expect(back.lines.first.isDiscounted, isTrue);
      expect(back.toRequest().saleId, 'sale-1');
    });

    test('an udhaar customer comes back too', () {
      final bill = const CartState().copyWith(
        paymentMode: PaymentMode.credit,
        creditCustomer: CustomerCredit(
          id: 'c1',
          storeId: storeId,
          name: 'Sharma ji',
          phoneNumber: '9000000000',
          creditLimitPaise: 50000,
          outstandingBalancePaise: 1200,
          createdAt: DateTime(2026, 5, 1),
        ),
      );
      final back = CartState.fromMap(jsonDecode(jsonEncode(bill.toMap())) as Map<String, dynamic>);
      expect((back.creditCustomer!.id, back.creditCustomer!.outstandingBalancePaise), ('c1', 1200));
    });

    test('after a restart it is on the counter again, and says so until it is touched', () async {
      final notes = MemoryNotes();
      final before = await reopened(notes);
      before.addMedicine(dolo, [doloBatch()], 15);
      await settle();

      final after = await reopened(notes);
      expect(after.bill.unitsByBatch, {doloId: 15});
      expect(after.bill.broughtBackAt, isNotNull);

      // Opened once more without touching it: still from the same time.
      final again = await reopened(notes);
      expect(again.bill.broughtBackAt!.difference(after.bill.broughtBackAt!).inSeconds, 0);

      again.setQuantity(0, 30, available: 150);
      expect(again.bill.broughtBackAt, isNull);
      await settle();
      expect((await reopened(notes)).bill.unitsByBatch, {doloId: 30});

      // Sold or cleared: nothing to bring back.
      again.clear();
      await settle();
      expect(notes.notes, isEmpty);
      expect((await reopened(notes)).hasAnything, isFalse);
    });

    test('a note that cannot be read is no bill, and new ones are kept as usual', () async {
      for (final text in ['', '{', '[]', '{"at": 5}', '{"bill": {"lines": [7]}}', '{"bill": "x"}']) {
        final notes = MemoryNotes({'bill': text});
        final cart = await reopened(notes);
        expect(cart.hasAnything, isFalse, reason: text);
        cart.addMedicine(dolo, [doloBatch()], 15);
        await settle();
        expect((await reopened(notes)).bill.unitsByBatch, {doloId: 15}, reason: text);
      }
    });

    test('a bill begun before the note was read is not replaced by it', () async {
      final notes = MemoryNotes();
      (await reopened(notes)).addMedicine(dolo, [doloBatch()], 15);
      await settle();
      final cart = counter();
      final reading = keepBill(cart, KeptNote(notes, 'bill'));
      cart.addMedicine(pan, [panBatch()], 10);
      await reading;
      expect(cart.bill.unitsByBatch, {panId: 10});
      await settle();
      expect((await reopened(notes)).bill.unitsByBatch, {panId: 10});
    });

    test('its record id is on the device before the sale is sent, and stays the same on every try', () async {
      final notes = _SlowNotes();
      final cart = await reopened(notes);
      cart.addMedicine(dolo, [doloBatch()], 15);
      var ids = 0;
      String newId() => 'sale-${++ids}';
      expect(await cart.startSaving(newId), 'sale-1');
      expect(cart.saving, isTrue);
      expect(notes.notes['bill'], contains('sale-1'));
      cart.savingFailed();
      expect(cart.saving, isFalse);

      // The app closes here. The bill comes back, and is still the same sale.
      final after = await reopened(notes);
      after.setQuantity(0, 30, available: 150);
      expect(await after.startSaving(newId), 'sale-1');
      after.finish(after.bill);
      expect(after.bill.saleId, isNull, reason: 'the next bill is another sale');
      after.addMedicine(pan, [panBatch()], 10);
      expect(await after.startSaving(newId), 'sale-2');
    });

    test('many changes at once: only the newest text is written after the one that is running', () async {
      final notes = _SlowNotes();
      final cart = await reopened(notes);
      for (var i = 1; i <= 40; i++) {
        i == 1 ? cart.addMedicine(dolo, [doloBatch()], 1) : cart.setQuantity(0, i, available: 150);
      }
      await settle();
      expect((await reopened(notes)).bill.unitsByBatch, {doloId: 40});
      expect(notes.writes, lessThan(5));
    });

    testWidgets('a disk that does not answer holds the sale up for two seconds at most', (tester) async {
      final cart = CartNotifier();
      addTearDown(cart.dispose);
      await keepBill(cart, KeptNote(_StuckNotes(), 'bill'));
      cart.addMedicine(dolo, [doloBatch()], 15);
      String? id;
      unawaited(cart.startSaving(() => 'sale-1').then((v) => id = v));
      await tester.pump(const Duration(milliseconds: 1900));
      expect(id, isNull);
      await tester.pump(const Duration(milliseconds: 200));
      expect(id, 'sale-1');
    });
  });

  group('Files on the counter computer', () {
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync('notes'));
    tearDown(() => folder.deleteSync(recursive: true));

    test('one file per note, swapped in whole, gone when empty', () async {
      final notes = FileNotes(Directory('${folder.path}/a/b'));
      expect(await notes.read('bill-store/1:u'), isNull);
      await notes.write('bill-store/1:u', '{"a":"दवा ₹5"}');
      expect(await notes.read('bill-store/1:u'), '{"a":"दवा ₹5"}');
      await notes.write('bill-store/1:u', 'second');
      expect(await notes.read('bill-store/1:u'), 'second');
      expect(Directory('${folder.path}/a/b').listSync().map((f) => f.uri.pathSegments.last), ['bill-store_1_u.json']);
      await notes.write('bill-store/1:u', null);
      await notes.write('bill-store/1:u', null);
      expect(await notes.read('bill-store/1:u'), isNull);
    });

    test('a power cut while writing leaves the earlier bill as it was', () async {
      final notes = FileNotes(folder);
      await notes.write('bill', 'whole');
      File('${folder.path}/bill.json.new').writeAsStringSync('{"hal');
      expect(await notes.read('bill'), 'whole');
      await notes.write('bill', 'next');
      expect(await notes.read('bill'), 'next');
    });

    test('a folder that cannot be made never stops the counter', () async {
      File('${folder.path}/file').writeAsStringSync('x');
      final cart = await reopened(FileNotes(Directory('${folder.path}/file/inside')));
      cart.addMedicine(dolo, [doloBatch()], 15);
      expect(await cart.startSaving(() => 'sale-1'), 'sale-1');
      expect(cart.bill.unitsByBatch, {doloId: 15});
    });
  });

  group('Bills on hold', () {
    CartState bill(Medicine m, Batch b, int units, {String customer = ''}) {
      final cart = CartNotifier()..addMedicine(m, [b], units);
      if (customer.isNotEmpty) cart.setCustomer(name: customer);
      final state = cart.takeOff();
      expect(cart.hasAnything, isFalse);
      cart.dispose();
      return state;
    }

    test('wait in order, are named after the customer or the medicine, and survive a restart', () async {
      final notes = MemoryNotes();
      final held = HeldBills(KeptNote(notes, 'held'));
      addTearDown(held.dispose);
      held
        ..hold(bill(dolo, doloBatch(), 15), now: DateTime(2026, 12, 23, 10))
        ..hold(const CartState())
        ..hold(bill(pan, panBatch(), 10, customer: ' Ramesh '), now: DateTime(2026, 12, 23, 10, 5));
      expect([for (final b in held.state) b.label], ['Dolo 650', 'Ramesh']);
      await settle();

      final after = HeldBills(KeptNote(notes, 'held'));
      addTearDown(after.dispose);
      await settle();
      expect([for (final b in after.state) (b.label, b.at)],
          [('Dolo 650', DateTime(2026, 12, 23, 10)), ('Ramesh', DateTime(2026, 12, 23, 10, 5))]);

      final first = after.state.first;
      expect(after.take(first.id)!.cart.unitsByBatch, {doloId: 15});
      expect(after.take(first.id), isNull, reason: 'pressed twice: only once');
      after.take(after.state.single.id);
      await settle();
      expect(notes.notes, isEmpty);
    });

    test('one that cannot be read does not take the others with it', () async {
      final notes = MemoryNotes();
      final held = HeldBills(KeptNote(notes, 'held'))..hold(bill(dolo, doloBatch(), 15));
      addTearDown(held.dispose);
      await settle();
      final saved = jsonDecode(notes.notes['held']!) as Map<String, dynamic>;
      notes.notes['held'] = jsonEncode({'bills': ['?', {'id': 'x'}, ...saved['bills'] as List]});
      final after = HeldBills(KeptNote(notes, 'held'));
      addTearDown(after.dispose);
      await settle();
      expect(after.state.map((b) => b.label), ['Dolo 650']);
    });

    test('an Undo on the phone reaches the bill on hold; one left empty goes', () {
      final held = HeldBills(null);
      addTearDown(held.dispose);
      final cart = counter()..addMedicine(dolo, [doloBatch()], 15);
      cart
        ..noteScan('scan-1', cart.addMedicine(dolo, [doloBatch()], 15))
        ..noteScan('scan-2', cart.addMedicine(pan, [panBatch()], 10));
      held.hold(cart.takeOff());
      expect(held.undoScan('other'), isFalse);
      expect(held.undoScan('scan-2'), isTrue);
      expect(held.state.single.cart.unitsByBatch, {doloId: 15 + 15});
      expect(held.undoScan('scan-1'), isTrue);
      expect(held.state.single.cart.unitsByBatch, {doloId: 15}, reason: 'what was typed stays');
      expect(held.undoScan('scan-1'), isFalse);

      final only = counter();
      only.noteScan('scan-3', only.addMedicine(pan, [panBatch()], 10));
      held.hold(only.takeOff());
      expect(held.state, hasLength(2));
      held.undoScan('scan-3');
      expect(held.state, hasLength(1));
    });
  });

  group('The price on the bill is the price it is saved at', () {
    test('a new MRP in Stock shows on the open bill; a lower price stays only while it is lower', () {
      final cart = counter()
        ..addMedicine(dolo, [doloBatch()], 15)
        ..addMedicine(pan, [panBatch()], 10)
        ..setLineRate(1, 1800);
      final before = cart.bill;
      cart.followStock(stock());
      expect(cart.bill, same(before), reason: 'nothing changed, nothing is redrawn');

      cart.followStock(stock(dolo_: 3300, pan_: 2200));
      expect([for (final l in cart.bill.lines) l.lineTotalPaise], [3300, 1800]);
      cart.followStock(stock(pan_: 1700));
      expect(cart.bill.lines[1].isDiscounted, isFalse);
      expect(cart.bill.lines[1].lineTotalPaise, 1700);
    });

    for (final (mrp, pays, what) in const [
      (3600, 6000, 'went up: the customer still paid what they paid'),
      (2500, 5000, 'came down: never above it'),
    ]) {
      test('correcting an old bill after its MRP $what', () async {
        final repo = LocalPharmacyRepository(
            storeId: storeId, actor: const Actor(uid: 'u', name: 'Yash', role: UserRole.owner), seedDemoData: false);
        await repo.receiveStock(receipt(dolo, mrpPaise: 3000));
        final cart = counter()..addMedicine(dolo, await repo.watchBatches().first, 30);
        final sale = await repo.checkout(cart.takeOff().toRequest());
        expect(sale.payablePaise, 6000);

        final b = (await repo.watchBatches().first).single;
        await repo.correctBatch(
            b.id,
            BatchCorrection(
                expiryDate: b.expiryDate, receivedAt: b.createdAt, mrpPaise: mrp, purchasePricePaise: b.purchasePricePaise));
        final edit = counter()
          ..loadForEdit(sale, medicines: {'dolo': dolo}, batches: {for (final b in await repo.watchBatches().first) b.id: b});
        expect(edit.bill.summary.payablePaise, pays);
        final saved = await repo.editSale(sale.id, edit.bill.toRequest());
        expect(saved.payablePaise, pays, reason: 'what the screen said is what is saved');
      });
    }
  });

  group('Once the sale is on record', () {
    SaleInvoice saleOf(CartState bill) => SaleInvoice(
          id: bill.saleId ?? 'sale-1',
          storeId: storeId,
          invoiceNumber: 'INV-1',
          createdAt: DateTime.now(),
          createdBy: 'u',
          createdByName: 'Yash',
          customerName: '',
          customerPhone: '',
          paymentMode: bill.paymentMode,
          lines: [
            for (final l in bill.lines)
              SaleLine(
                medicineId: l.medicineId,
                batchId: l.batchId,
                name: l.name,
                batchNumber: l.batchNumber,
                expiryDate: l.expiryDate,
                hsnCode: '',
                gstRate: l.gstRate,
                scheduleType: l.scheduleType,
                unitsPerPack: l.unitsPerPack,
                quantity: l.quantity,
                mrpPaise: l.mrpPaise,
                lineTotalPaise: l.lineTotalPaise,
                costPaise: 0,
              ),
          ],
          slabs: const [],
          grossPaise: bill.subtotalPaise,
          payablePaise: bill.summary.payablePaise,
        );

    test('only what is on it comes off the counter; a scan that stays can still be undone', () {
      final cart = counter()..addMedicine(dolo, [doloBatch()], 15);
      cart.noteScan('scan-1', cart.addMedicine(dolo, [doloBatch()], 15));
      final sale = saleOf(cart.bill);
      expect(cart.bill.isOnRecordAs(sale), isTrue);

      // The answer never came; two more scans before the sale was found.
      cart.noteScan('scan-2', cart.addMedicine(dolo, [doloBatch()], 15));
      cart.noteScan('scan-3', cart.addMedicine(pan, [panBatch()], 10));
      expect(cart.bill.isOnRecordAs(sale), isFalse);
      expect(cart.finish(cart.bill, sale), 2);
      expect(cart.bill.unitsByBatch, {doloId: 15, panId: 10});
      expect(cart.bill.scans.keys, unorderedEquals(['scan-2', 'scan-3']));
      expect(cart.undoScan('scan-1'), isFalse, reason: 'it is on the saved bill');
      expect(cart.undoScan('scan-3'), isTrue);
      expect(cart.bill.unitsByBatch, {doloId: 15});
    });

    test('a discount or payment changed after it was saved is noticed', () {
      final cart = counter()..addMedicine(dolo, [doloBatch()], 15);
      final sale = saleOf(cart.bill);
      expect(cart.bill.copyWith(paymentMode: PaymentMode.upi).isOnRecordAs(sale), isFalse);
      expect(cart.bill.copyWith(billDiscountPaise: 500).isOnRecordAs(sale), isFalse);
    });
  });
}
