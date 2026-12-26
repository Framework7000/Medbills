import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException, TransactionHandler;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nuskha_pms/data/direct_transactions.dart';
import 'package:nuskha_pms/data/firestore_pharmacy_repository.dart';
import 'package:nuskha_pms/data/pharmacy_repository.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart';
import 'package:nuskha_pms/domain/services/checkout_engine.dart';
import 'package:nuskha_pms/domain/services/stock_adjustment.dart';

import '../support/fixtures.dart';
import '../support/rest_store.dart';
import 'pharmacy_repository_test.dart' show contract, counter, owner;

/// Counts how often a save went through the SDK after all.
class _Sdk extends FakeFirebaseFirestore {
  int saves = 0;
  String? refusesWith;

  @override
  Future<T> runTransaction<T>(TransactionHandler<T> transactionHandler,
      {Duration timeout = const Duration(seconds: 30), int maxAttempts = 5}) {
    saves++;
    if (refusesWith != null) throw FirebaseException(plugin: 'cloud_firestore', code: refusesWith!);
    return super.runTransaction(transactionHandler, timeout: timeout, maxAttempts: maxAttempts);
  }
}

String _proof(DateTime until) {
  String part(Map<String, Object> m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': 'u-owner', 'exp': until.millisecondsSinceEpoch ~/ 1000})}.';
}

void main() {
  late _Sdk db;
  late RestStore server;
  late DirectTransactions way;
  late DateTime now;
  late List<bool> askedForProof;

  void open() {
    db = _Sdk();
    server = RestStore(db);
    now = DateTime.now();
    askedForProof = [];
    way = DirectTransactions(
      project: 'test',
      client: server,
      now: () => now,
      token: (fresh) async {
        askedForProof.add(fresh);
        return _proof(now.add(const Duration(hours: 1)));
      },
    );
  }

  FirestorePharmacyRepository as(Actor actor) => FirestorePharmacyRepository(db, storeId: storeId, actor: actor, direct: way);

  group('saved the direct way,', () {
    contract((actor) {
      open();
      db.collection('stores').doc(storeId).set({'storeId': storeId, 'name': 'Test Pharmacy'});
      return as(actor);
    }, as: as);

    tearDown(() {
      expect(db.saves, 0, reason: 'nothing had to go through the SDK');
      expect(server.asked, isNotEmpty);
    });
  });

  group('a bill with five medicines', () {
    late FirestorePharmacyRepository repo;
    final five = [for (final id in ['a', 'b', 'c', 'd', 'e']) receipt(medicine(id, name: 'Medicine $id'))];
    CheckoutRequest bill(String id, {int units = 15}) => CheckoutRequest(
          saleId: id,
          lines: [for (final r in five) CheckoutLineRequest(medicineId: r.medicine.id, batchId: r.batchId, quantity: units)],
          paymentMode: PaymentMode.cash,
        );
    Future<List<int>> left() async => [for (final b in await repo.watchBatches().first) b.quantity];
    Future<int> bills() async => (await repo.watchRecentSales().first).length;

    setUp(() async {
      open();
      repo = as(owner);
      for (final r in five) {
        await repo.receiveStock(r);
      }
      server.asked.clear();
    });

    test('takes two trips: everything read at once, everything written at once', () async {
      await repo.checkout(bill('one'));
      // The bill itself, the counter, five batches and five medicines; then
      // five batches, the counter and the bill, and five medicines looked at.
      expect(server.asked, ['batchGet 12', 'commit 12']);
      expect(await left(), everyElement(135));

      server.asked.clear();
      await repo.cancelSale('one', 'Wrong medicine');
      expect(server.asked, ['batchGet 1', 'batchGet 10', 'commit 12']);
      expect(await left(), everyElement(150));
      expect(db.saves, 0);
    });

    test('is worked out again when another counter was faster: both sales count', () async {
      final other = five.first.batchId;
      server.meanwhile = () => db.collection('stores').doc(storeId).collection('batches').doc(other).update({'quantity': 100});
      await repo.checkout(bill('one'));
      expect(server.asked, ['batchGet 12', 'commit 12', 'batchGet 12', 'commit 12']);
      expect(await left(), [85, 135, 135, 135, 135]);
      expect(await bills(), 1);
    });

    test('and also when only something it looked at has changed', () async {
      server.meanwhile = () => db.collection('stores').doc(storeId).collection('medicines').doc('c').update({'name': 'New name'});
      final sale = await repo.checkout(bill('one'));
      expect(sale.lines[2].name, 'New name');
      expect(server.asked, hasLength(4));
      expect(await bills(), 1);
    });

    test('is on record once, also when only the answer was lost', () async {
      server.answerLost = true;
      final sale = await repo.checkout(bill('one'));
      expect(sale.id, 'one');
      expect(await bills(), 1);
      expect(await left(), everyElement(135));
      expect(db.saves, 0);
    });

    test('that asks for more than there is says so, and nothing is tried again', () async {
      await expectLater(repo.checkout(bill('one', units: 151)), throwsA(isA<CheckoutException>()));
      expect(server.asked, ['batchGet 12']);
      expect(await bills(), 0);
      expect(db.saves, 0);
    });

    test('goes through the SDK when the direct way fails, and so do the next ones for a while', () async {
      server.sayInstead.add(http.Response('<html>Please sign in to this Wi-Fi</html>', 200));
      await repo.checkout(bill('one'));
      expect((db.saves, await bills()), (1, 1));
      expect(way.usable, isFalse);
      server.asked.clear();
      await repo.checkout(bill('two'));
      expect((db.saves, await bills()), (2, 2));
      expect(server.asked, isEmpty);
      now = now.add(const Duration(minutes: 11));
      await repo.checkout(bill('three'));
      expect((db.saves, await bills()), (2, 3));
      expect(server.asked, ['batchGet 12', 'commit 12']);
      // A way that never works is tried less and less often.
      for (final minutes in [10, 40, 90]) {
        server.sayInstead.add(http.Response('<html></html>', 200));
        await repo.checkout(bill('again $minutes'));
        now = now.add(Duration(minutes: minutes - 1));
        expect(way.usable, isFalse, reason: 'after ${minutes - 1} minutes');
        now = now.add(const Duration(minutes: 2));
        expect(way.usable, isTrue, reason: 'after ${minutes + 1} minutes');
      }
    });

    test('also when the web address can not be reached but the SDK gets through', () async {
      server.offline = true;
      await repo.checkout(bill('one'));
      expect((db.saves, await bills()), (1, 1));
    });

    test('refused by the rules is asked again, at last through the SDK, and then believed', () async {
      http.Response no() => RestStore.problem(403, 'PERMISSION_DENIED');
      final Matcher refused = throwsA(isA<FirebaseException>().having((e) => e.code, 'code', 'permission-denied'));
      server.sayInstead.addAll([for (var i = 0; i < 40; i++) no()]);
      db.refusesWith = 'permission-denied';
      await expectLater(repo.checkout(bill('one')), refused);
      expect(db.saves, 1);
      // Refused only here, for whatever reason: the bill is saved, and the
      // next one doesn't try this way first.
      db.refusesWith = null;
      await repo.checkout(bill('one'));
      expect((db.saves, await bills(), way.usable), (2, 1, false));
    });

    test('shows who is asking; the proof is renewed when it ends or is turned down', () async {
      askedForProof.clear();
      await repo.checkout(bill('one'));
      expect(askedForProof, isEmpty, reason: 'the one from receiving stock is still good');
      now = now.add(const Duration(minutes: 58));
      await repo.checkout(bill('two'));
      expect(askedForProof, [true]);
      server.sayInstead.add(RestStore.problem(401, 'UNAUTHENTICATED'));
      await repo.checkout(bill('three'));
      expect(askedForProof, [true, true]);
      expect(await bills(), 3);
      expect(db.saves, 0);
    });
  });

  test('a receipt goes in without the supplier accounts where their rules are missing', () async {
    open();
    http.Response no() => RestStore.problem(403, 'PERMISSION_DENIED');
    // All at once, then the first of them alone; the SDK agrees.
    server.sayInstead.addAll([no(), no()]);
    db.refusesWith = 'permission-denied';
    final repo = as(owner);
    final saving = repo.receiveStock(receipt(medicine('dolo')));
    await expectLater(saving, completion(isFalse));
    expect((await repo.watchBatches().first).single.quantity, 150);
  });

  test('what the Windows SDK says instead of a code is understood', () {
    String code(String code, [String? message]) =>
        FirestorePharmacyRepository.named(FirebaseException(plugin: 'cloud_firestore', code: code, message: message)).code;
    // As it came from the real one, without internet.
    expect(code('failed to connect to all addresses; last error: unavailable: ipv4:127.0.0.1:8081: connection reset'), 'unavailable');
    expect(code('unknown', 'Missing or insufficient permissions.'), 'permission-denied');
    expect(code('unknown', 'Transaction timed out.'), 'deadline-exceeded');
    expect(code('unknown', 'Something else.'), 'unknown');
    expect(code('aborted', 'The server is unavailable, it says.'), 'aborted');
  });

  test('no internet to renew the proof: said so, and this way is not given up', () async {
    open();
    var internet = true;
    way = DirectTransactions(
      project: 'test',
      client: server,
      now: () => now,
      token: (_) async => internet
          ? _proof(now.add(const Duration(hours: 1)))
          : throw FirebaseException(plugin: 'firebase_auth', code: 'network-request-failed', message: 'No network.'),
    );
    await as(owner).receiveStock(receipt(medicine('dolo')));
    now = now.add(const Duration(hours: 2));
    internet = false;
    await expectLater(way.run((tx) => tx.get(db.doc('stores/$storeId'))),
        throwsA(isA<FirebaseException>().having((e) => e.code, 'code', 'unavailable')));
    expect(way.usable, isTrue);
    internet = true;
    await as(owner).receiveStock(receipt(medicine('dolo'), packs: 1));
    expect(db.saves, 0);
  });

  test('nobody signed in: left to the SDK', () async {
    open();
    way = DirectTransactions(project: 'test', client: server, token: (_) async => null);
    await as(owner).receiveStock(receipt(medicine('dolo')));
    expect(db.saves, 1);
    expect(server.asked, isEmpty);
  });

  test('counter staff are held to what they may do, as before', () async {
    open();
    await as(owner).receiveStock(receipt(medicine('dolo')));
    await expectLater(
      as(counter).adjustBatchStock(receipt(medicine('dolo')).batchId,
          const StockAdjustment(newQuantity: 3, reason: AdjustReason.count)),
      throwsA(isA<NotPermittedException>()),
    );
  });

  test('values keep their kind on the way there and back', () {
    final at = DateTime.utc(2026, 12, 26, 10, 24, 16, 123, 456);
    final all = <String, Object?>{
      'text': 'Dolo "650" ₹ दवा',
      'whole': 9007199254740991,
      'minus': -5,
      'part': 12.5,
      'yes': true,
      'nothing': null,
      'at': at,
      'list': [1, 'two', <Object?>[], {'three': 3}],
      'map': {'0': 5, 'deep': {'er': null}},
      'empty': <String, Object?>{},
    };
    final there = DirectValue.fields(all);
    expect(there['whole'], {'integerValue': '9007199254740991'});
    expect(there['part'], {'doubleValue': 12.5});
    expect(there['at'], {'timestampValue': '2026-12-26T10:24:16.123456Z'});
    final back = DirectValue.map(jsonDecode(jsonEncode(there)) as Map);
    expect((back.remove('at') as dynamic).toDate(), at.toLocal());
    expect(back, {...all}..remove('at'));
    // An empty map or list may come back without its inside.
    expect(DirectValue.map({'m': {'mapValue': {}}, 'l': {'arrayValue': {}}}), {'m': {}, 'l': []});
    expect(() => DirectValue.of(Uri()), throwsA(isA<NotThisWay>()));
  });
}
