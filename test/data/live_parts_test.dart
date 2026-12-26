import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/data/firestore_pharmacy_repository.dart';
import 'package:nuskha_pms/data/live_parts.dart';
import 'package:nuskha_pms/data/pharmacy_repository.dart';
import 'package:nuskha_pms/domain/models/app_user.dart';
import 'package:nuskha_pms/domain/models/batch.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart';

import '../support/fixtures.dart';

/// Lets everything that is on its way arrive.
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 25));

class _Cuts extends PartsMemory {
  final saved = <String, List<String>>{};
  @override
  Future<List<String>?> load(String name) async => saved[name];
  @override
  void save(String name, List<String> at) => saved[name] = at;
}

void main() {
  late FakeFirebaseFirestore db;
  late CollectionReference<Map<String, dynamic>> batches;
  setUp(() {
    db = FakeFirebaseFirestore();
    batches = db.collection('stores').doc(storeId).collection('batches');
  });

  FirestorePharmacyRepository shop({PartsMemory? cuts}) => FirestorePharmacyRepository(db,
      storeId: storeId, actor: const Actor(uid: 'o', name: 'Yash', role: UserRole.owner), cuts: cuts);
  Batch some(int medicine, int number, {int quantity = 10}) =>
      batch('az_$medicine', 'B$number', expiry: DateTime(2028, 5, 31), quantity: quantity);
  Future<void> put(Batch b) => batches.doc(b.id).set(b.toMap());
  Future<Map<String, int>> inStore() async =>
      {for (final d in (await batches.get()).docs) d.id: (d.data()['quantity'] as num).toInt()};
  Map<String, int> heard(List<Batch>? all) => {for (final b in all ?? const <Batch>[]) b.id: b.quantity};

  test('a big list of batches is cut into parts that always make up the whole', () async {
    for (var i = 0; i < 700; i++) {
      await put(some(100 + i * 7, i));
    }
    final cuts = _Cuts();
    List<Batch>? all;
    final sub = shop(cuts: cuts).watchBatches().listen((b) => all = b);
    await settle();
    expect(heard(all), await inStore());
    final at = cuts.saved.values.single;
    expect(at.length, inInclusiveRange(3, 5), reason: 'about 150 in each');
    expect(at, [...at]..sort());

    // Sold, received, a medicine more, a batch gone: in any part.
    final r = math.Random(3);
    for (var turn = 0; turn < 60; turn++) {
      final ids = all!.map((b) => b.id).toList();
      switch (r.nextInt(4)) {
        case 0:
          await put(some(r.nextInt(9000), 1000 + turn));
        case 1:
          await batches.doc(ids[r.nextInt(ids.length)]).delete();
        default:
          await batches.doc(ids[r.nextInt(ids.length)]).update({'quantity': r.nextInt(500)});
      }
      await settle();
      expect(heard(all), await inStore(), reason: 'turn $turn');
      expect(all!.map((b) => b.id).toSet(), hasLength(all!.length), reason: 'none twice');
    }
    await sub.cancel();

    // The next time it begins with the parts of this time.
    final before = List.of(at);
    List<Batch>? again;
    final next = shop(cuts: cuts).watchBatches().listen((b) => again = b);
    await settle();
    expect(heard(again), await inStore());
    expect(cuts.saved.values.single, before);
    await next.cancel();
  });

  test('what did not change stays the same object, and is not read again', () async {
    for (var i = 0; i < 400; i++) {
      await put(some(100 + i, i));
    }
    List<Batch>? all;
    final cuts = _Cuts();
    final sub = shop(cuts: cuts).watchBatches().listen((b) => all = b);
    await settle();
    await settle();
    expect(cuts.saved, isNotEmpty, reason: 'the parts have taken over');
    await batches.doc(some(300, 200).id).update({'quantity': 8});
    await settle();
    final before = {for (final b in all!) b.id: b};
    final sold = some(150, 50).id;
    await batches.doc(sold).update({'quantity': 3});
    await settle();
    expect(all, hasLength(400));
    for (final b in all!) {
      expect(identical(b, before[b.id]), b.id != sold, reason: b.id);
    }
    expect(all!.firstWhere((b) => b.id == sold).quantity, 3);
    await sub.cancel();
  });

  test('a small shop is followed whole, and an empty one too', () async {
    final cuts = _Cuts();
    List<Batch>? all;
    final sub = shop(cuts: cuts).watchBatches().listen((b) => all = b);
    await settle();
    expect(all, isEmpty);
    await put(some(1, 1));
    await settle();
    expect(all!.single.quantity, 10);
    expect(cuts.saved, isEmpty);
    await sub.cancel();
  });

  test('a list no cut can make even is not cut again and again', () async {
    for (var i = 0; i < 320; i++) {
      await put(some(7, i)); // all of one medicine
    }
    var opened = 0;
    var now = DateTime(2026, 12, 26, 11);
    final parts = LiveParts<String>(
      parts: (_) {
        opened++;
        return [batches];
      },
      make: (d) => d.id,
      tooUneven: (lengths) => lengths.single > 300,
      now: () => now,
    );
    List<String>? all;
    final sub = parts.watch().listen((x) => all = x);
    await settle();
    for (var i = 0; i < 5; i++) {
      await batches.doc(all!.first).update({'quantity': i});
      await settle();
    }
    expect(opened, 2, reason: 'at the start, and one try');
    now = now.add(LiveParts.between);
    await batches.doc(all!.first).update({'quantity': 50});
    await settle();
    expect(opened, 3);
    expect(all, hasLength(320));
    await sub.cancel();
  });

  test('a record that cannot be read is an error, not a list that never comes', () async {
    await put(some(1, 1));
    final parts = LiveParts<int>(
      parts: (_) => [batches],
      make: (d) => d.data()['quantity'] as int,
      tooUneven: (_) => false,
    );
    final errors = <Object>[];
    var closed = false;
    parts.watch().listen((_) {}, onError: errors.add, onDone: () => closed = true);
    await settle();
    expect(errors, isEmpty);
    await batches.doc('broken').set({'quantity': 'many'});
    await settle();
    expect(errors, hasLength(1));
    expect(closed, isTrue);
  });

  test('all who listen share the parts; the last to go closes them', () async {
    await put(some(1, 1));
    final repo = shop();
    final heardA = <int>[], heardB = <int>[];
    final a = repo.watchBatches().listen((b) => heardA.add(b.length));
    await settle();
    final b = repo.watchBatches().listen((b) => heardB.add(b.length));
    await settle();
    expect(heardB, [1], reason: 'what is known already, at once');
    await put(some(2, 2));
    await settle();
    expect((heardA.last, heardB.last), (2, 2));
    await a.cancel();
    await put(some(3, 3));
    await settle();
    expect(heardB.last, 3);
    await b.cancel();
    final c = repo.watchBatches().listen((b) => heardA.add(b.length));
    await settle();
    expect(heardA.last, 3, reason: 'and it can be opened again');
    await c.cancel();
  });

  group('the latest of a list that grows', () {
    test('comes newest first, only so many, with whatever is added, changed or taken away', () async {
      final events = db.collection('events');
      final now = DateTime.now();
      for (var i = 0; i < 90; i++) {
        await events.doc('e$i').set({'createdAt': now.subtract(Duration(minutes: i * 3)), 'n': i});
      }
      final parts = LiveParts<(String, int)>(
        parts: (_) {
          final at = DateTime.now().subtract(const Duration(minutes: 10));
          return [
            events.where('createdAt', isGreaterThanOrEqualTo: at).orderBy('createdAt', descending: true),
            events.where('createdAt', isLessThan: at).orderBy('createdAt', descending: true).limit(50),
          ];
        },
        make: (d) => (d.id, d.data()['n'] as int),
        tooUneven: (lengths) => lengths.first > 12,
        limit: 50,
      );
      List<(String, int)>? all;
      final sub = parts.watch().listen((x) => all = x);
      Future<void> same() async {
        await settle();
        final whole = await events.orderBy('createdAt', descending: true).limit(50).get();
        expect(all, [for (final d in whole.docs) (d.id, d.data()['n'])]);
      }

      await same();
      for (var i = 0; i < 25; i++) {
        await events.doc('new$i').set({'createdAt': DateTime.now(), 'n': 1000 + i});
        if (i % 5 == 0) await events.doc('e${20 + i}').update({'n': 7000 + i}); // an older one
        if (i % 7 == 0) await events.doc('e$i').delete();
        await same();
      }
      // Dated by a counter whose clock is an hour behind.
      await events.doc('late').set({'createdAt': DateTime.now().subtract(const Duration(hours: 1)), 'n': 5});
      await same();
      await sub.cancel();
    });
  });

  test('a long history is read page by page, each record once', () async {
    final sales = db.collection('stores').doc(storeId).collection('sales');
    final day = DateTime(2026, 11, 3, 9);
    // 40 at the very same moment lie across the end of a page.
    DateTime at(int i) => day.add(Duration(minutes: i >= 280 && i < 320 ? 280 : i));
    for (var i = 0; i < 700; i++) {
      await sales.doc('s$i').set(SaleInvoice(
        id: 's$i',
        storeId: storeId,
        invoiceNumber: 'INV/$i',
        createdAt: at(i),
        createdBy: 'o',
        createdByName: 'Yash',
        customerName: SaleInvoice.walkIn,
        customerPhone: '',
        paymentMode: PaymentMode.cash,
        lines: const [],
        slabs: const [],
        grossPaise: i,
        payablePaise: i,
      ).toMap());
    }
    final repo = shop();
    for (final (from, to) in [(0, 700), (5, 690), (690, 700), (300, 301), (800, 900)]) {
      final a = day.add(Duration(minutes: from)), b = day.add(Duration(minutes: to));
      final read = (await repo.readSales(a, b)).items;
      final expected = {
        for (var i = 0; i < 700; i++)
          if (!at(i).isBefore(a) && at(i).isBefore(b)) 's$i',
      };
      expect(read.map((s) => s.id).toSet(), expected, reason: '$from to $to');
      expect(read, hasLength(expected.length));
      for (var i = 1; i < read.length; i++) {
        expect(read[i].createdAt.isAfter(read[i - 1].createdAt), isFalse);
      }
    }
  });

  test('the latest bills: today in one part, the days before in another, and always the latest 300', () async {
    final sales = db.collection('stores').doc(storeId).collection('sales');
    final now = DateTime.now(), midnight = DateTime(now.year, now.month, now.day);
    Future<void> sell(String id, DateTime at, {int paise = 100}) => sales.doc(id).set(SaleInvoice(
          id: id,
          storeId: storeId,
          invoiceNumber: 'INV/$id',
          createdAt: at,
          createdBy: 'o',
          createdByName: 'Yash',
          customerName: SaleInvoice.walkIn,
          customerPhone: '',
          paymentMode: PaymentMode.cash,
          lines: const [],
          slabs: const [],
          grossPaise: paise,
          payablePaise: paise,
        ).toMap());
    for (var i = 0; i < 320; i++) {
      await sell('old$i', midnight.subtract(Duration(minutes: 7 * i + 1)));
    }
    List<SaleInvoice>? all;
    final sub = shop().watchRecentSales().listen((s) => all = s);
    await settle();
    expect(all, hasLength(300));
    expect(all!.first.id, 'old0');
    final before = {for (final s in all!) s.id: s};

    await sell('new1', midnight.add(const Duration(seconds: 1)));
    await sell('new2', midnight.add(const Duration(seconds: 2)));
    await settle();
    expect(all, hasLength(300));
    expect(all!.take(3).map((s) => s.id), ['new2', 'new1', 'old0']);
    expect(all!.skip(2).every((s) => identical(s, before[s.id])), isTrue, reason: 'nothing old is read again');

    // One of last week is corrected on another counter.
    await sales.doc('old200').update({'payablePaise': 5500});
    await settle();
    expect(all!.firstWhere((s) => s.id == 'old200').payablePaise, 5500);
    expect(all!.take(2).map((s) => s.id), ['new2', 'new1']);
    await sub.cancel();
  });
}
