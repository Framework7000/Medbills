// How long the app stands still while a bill is saved: the real app's way of
// saving, with the real Firebase of this device, to the emulators that
// shop.mjs has set up. A project named "demo-…" can't reach a live store.
//
//   flutter build windows --release -t speed/save.dart
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:nuskha_pms/data/direct_transactions.dart';
import 'package:nuskha_pms/data/firestore_pharmacy_repository.dart';
import 'package:nuskha_pms/data/pharmacy_repository.dart';
import 'package:nuskha_pms/domain/models/app_user.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart';
import 'package:nuskha_pms/domain/models/sale_return.dart';
import 'package:nuskha_pms/domain/services/checkout_engine.dart';

final _ask = http.Client();
Future<void> tell(String what, [Map<String, String>? more]) =>
    _ask.get(Uri(scheme: 'http', host: '127.0.0.1', port: 8082, path: '/$what', queryParameters: more));
Future<void> say(String line) => tell('say', {'line': line});

/// Counts how long nothing else could happen.
class Stillness {
  final _since = Stopwatch()..start();
  late final Timer _timer;
  int _last = 0, longest = 0, total = 0;

  Stillness() {
    _timer = Timer.periodic(const Duration(milliseconds: 4), (_) => _look());
  }
  void _look() {
    final now = _since.elapsedMilliseconds, gap = now - _last;
    _last = now;
    if (gap > longest) longest = gap;
    if (gap > 34) total += gap; // two pictures missed
  }

  String end() {
    _look();
    _timer.cancel();
    return 'took ${'$_last'.padLeft(5)} ms, the app stood still ${'$total'.padLeft(5)} ms (longest $longest)';
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ColoredBox(color: Colors.white));
  var wrong = 0;
  Future<void> check(String what, Object? found, Object? expected) async {
    if ('$found' == '$expected') return;
    wrong++;
    await say('WRONG: $what is $found, not $expected');
  }

  try {
    await Firebase.initializeApp(
      options: const FirebaseOptions(apiKey: 'fake', appId: '1:1:web:1', messagingSenderId: '1', projectId: 'demo-medbills'),
    );
    final db = FirebaseFirestore.instance..useFirestoreEmulator('127.0.0.1', 8081);
    await FirebaseAuth.instance.useAuthEmulator('127.0.0.1', 9099);
    final user = (await FirebaseAuth.instance.signInWithEmailAndPassword(email: 'yash@test.local', password: 'secret123')).user!;
    final actor = Actor(uid: user.uid, name: 'Yash', role: UserRole.owner);
    DirectTransactions straight(int port) => DirectTransactions(
          project: 'demo-medbills',
          host: Uri.parse('http://127.0.0.1:$port'),
          token: (fresh) async => FirebaseAuth.instance.currentUser?.getIdToken(fresh),
        );
    FirestorePharmacyRepository shop([DirectTransactions? direct]) =>
        FirestorePharmacyRepository(db, storeId: 'store_primary', actor: actor, direct: direct);

    // The counter follows its stock and its bills, as always.
    final live = shop();
    var stock = <String, int>{};
    var bills = <SaleInvoice>[];
    live.watchBatches().listen((all) => stock = {for (final b in all) b.medicineId: b.quantity});
    live.watchRecentSales().listen((all) => bills = all);
    await Future.doWhile(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return stock.length < 16;
    }).timeout(const Duration(seconds: 30));
    Future<void> arrive() => Future<void>.delayed(const Duration(milliseconds: 600));

    CheckoutRequest five({String? id, int units = 10}) => CheckoutRequest(
          saleId: id,
          lines: [for (var i = 1; i <= 5; i++) CheckoutLineRequest(medicineId: 'm$i', batchId: 'm${i}__B1', quantity: units)],
          paymentMode: PaymentMode.cash,
        );
    Future<T?> timed<T>(String name, Future<T> Function() work) async {
      final still = Stillness();
      T? result;
      String? said;
      try {
        result = await work();
      } on CheckoutException catch (e) {
        said = 'not enough stock (${e.problems.length} lines)';
      } on FirebaseException catch (e) {
        said = 'error "${e.code}"';
      } catch (e) {
        said = '${e.runtimeType} $e';
      }
      await say('${name.padRight(44)} ${still.end()}${said == null ? '' : '; $said'}');
      return result;
    }

    // ---- what a sale costs, both ways
    var sold = 0;
    for (final (name, repo) in [('through the SDK', shop()), ('the direct way', shop(straight(8081)))]) {
      for (var i = 1; i <= 3; i++) {
        final sale = await timed('$name: a bill of five medicines', () => repo.checkout(five()));
        if (sale != null) sold++;
        await arrive();
      }
      await timed('$name: more than there is', () => repo.checkout(five(units: 5000)));
      await arrive();
    }
    await check('sales made', sold, 6);
    await check('stock of the first medicine', stock['m1'], 1000 - 60);
    await check('bills on the list', bills.length, 6);
    await check('their numbers', {for (final b in bills) b.invoiceNumber}.length, 6);

    // ---- every other kind of save, the direct way
    final repo = shop(straight(8081));
    final first = bills.last;
    await timed('one strip comes back', () => repo.returnSaleItems(saleId: first.id, units: {0: 10}, refundMode: RefundMode.cash));
    await arrive();
    await check('stock after the return', stock['m1'], 950);
    final corrected = await timed('a bill is corrected', () => repo.editSale(bills.first.id, five(units: 20)));
    await arrive();
    await check('stock after the correction', stock['m1'], 940);
    if (corrected != null) await timed('and cancelled', () => repo.cancelSale(corrected.id, 'Test'));
    await arrive();
    await check('stock after cancelling', stock['m1'], 960);

    // ---- when the direct way is blocked, and when there is no line at all
    final blocked = shop(straight(9));
    await timed('direct way blocked: saved through the SDK', () => blocked.checkout(five(id: 'blocked')));
    await arrive();
    await check('stock after that', stock['m1'], 950);
    await tell('off');
    await timed('no internet, the direct way', () => repo.checkout(five(id: 'later')));
    await timed('no internet, through the SDK', () => shop().checkout(five(id: 'later')).timeout(const Duration(seconds: 40)));
    await tell('on');
    await Future<void>.delayed(const Duration(seconds: 2));
    await timed('internet back, the same bill again', () => repo.checkout(five(id: 'later')));
    // The lists wake up again a little later, each by itself.
    for (var i = 0; i < 150 && (stock['m1'] != 940 || !bills.any((b) => b.id == 'later')); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    await check('stock at the end', stock['m1'], 940);
    await check('that bill is on the list', bills.where((b) => b.id == 'later').length, 1);
  } catch (e, s) {
    wrong++;
    await say('WRONG: $e\n$s');
  }
  await say(wrong == 0 ? 'done: all right' : 'done: $wrong WRONG');
}
