// Measures how fast the app is: the real app, in release mode, with a shop's
// worth of data that exists only here (it can't reach the live store), worked
// by itself step by step. See README.md in this folder.
//
//   flutter build windows --release -t speed/measure.dart
//
// Each line says how long the frames of a step took to build ("UI") and to
// draw ("raster"), and how many came too late for the screen.
import 'dart:async';
import 'dart:developer' as dev;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' show LiveWidgetController, find;
import 'package:nuskha_pms/data/local_pharmacy_repository.dart';
import 'package:nuskha_pms/data/pharmacy_repository.dart';
import 'package:nuskha_pms/data/repositories/india_catalogue.dart';
import 'package:nuskha_pms/domain/models/app_user.dart';
import 'package:nuskha_pms/domain/models/batch.dart';
import 'package:nuskha_pms/domain/models/medicine.dart';
import 'package:nuskha_pms/domain/models/purchase_record.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart';
import 'package:nuskha_pms/domain/models/schedule_type.dart';
import 'package:nuskha_pms/domain/services/checkout_engine.dart';
import 'package:nuskha_pms/domain/services/invoice_number.dart';
import 'package:nuskha_pms/presentation/app.dart';
import 'package:nuskha_pms/presentation/home_shell.dart';
import 'package:nuskha_pms/presentation/inventory/inventory_screen.dart' show MedicineDetailScreen;
import 'package:nuskha_pms/presentation/sales/invoice_view.dart';
import 'package:nuskha_pms/presentation/scenery/scenery.dart';
import 'package:nuskha_pms/presentation/widgets/wheel_glide.dart';
import 'package:nuskha_pms/state/appearance.dart';
import 'package:nuskha_pms/state/providers.dart';

final env = Platform.environment;

/// To a file as well: a Windows app has no console.
void say(String line) {
  stdout.writeln(line);
  final to = env['SPEED_OUT'];
  if (to != null) File(to).writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
}

/// Older versions of the app don't know this yet.
void keepStill() {
  try {
    (SceneClock.instance as dynamic).working();
  } catch (_) {}
}
int number(String name, int or) => int.tryParse(env[name] ?? '') ?? or;

Object? _normalise(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is Map) return value.map((k, v) => MapEntry(k as String, _normalise(v)));
  if (value is List) return value.map(_normalise).toList();
  return value;
}

Object? _stored(Object? value) {
  if (value is DateTime) return Timestamp.fromDate(value);
  if (value is Map) return value.map((k, v) => MapEntry(k as String, _stored(v)));
  if (value is List) return value.map(_stored).toList();
  return value;
}

Map<String, dynamic> _read(Map<String, dynamic> doc) => Map<String, dynamic>.from(_normalise(doc)! as Map);

/// A shop as it stands in the store, read the way the app reads it: every
/// change brings the whole list again.
class ShopRepository extends LocalPharmacyRepository {
  ShopRepository(List<Medicine> all, {required int sales, required int purchases})
      : super(storeId: 'shop', actor: const Actor(uid: 'o', name: 'Yash', role: UserRole.owner), seedDemoData: false) {
    final r = math.Random(7), now = DateTime.now();
    for (final m in all) {
      medicines[m.id] = _doc(m.toMap());
      final n = r.nextInt(10) < 6 ? 1 : 2 + r.nextInt(2);
      for (var i = 0; i < n; i++) {
        final b = Batch(
          id: Batch.idFor(m.id, 'B${r.nextInt(99999)}'),
          storeId: storeId,
          medicineId: m.id,
          batchNumber: 'B${r.nextInt(99999)}',
          expiryDate: Batch.endOfMonth(now.year + r.nextInt(3), 1 + r.nextInt(12)),
          purchasePricePaise: 4000 + r.nextInt(20000),
          mrpPaise: 30000 + r.nextInt(30000),
          quantity: r.nextInt(8) == 0 ? 0 : m.unitsPerPack * (1 + r.nextInt(30)),
          createdAt: now.subtract(Duration(days: r.nextInt(300))),
        );
        batches[b.id] = _doc(b.toMap());
      }
    }
    final stock = [for (final b in batches.values) Batch.fromMap(_read(b))];
    final byId = {for (final m in all) m.id: m};
    for (var i = 0; i < sales; i++) {
      final at = now.subtract(Duration(minutes: (i * 60 * 24 * 90 / sales).round()));
      final lines = [
        for (var k = 0; k < 1 + r.nextInt(4); k++)
          () {
            final b = stock[r.nextInt(stock.length)], m = byId[b.medicineId]!;
            return SaleLine(
                medicineId: m.id,
                batchId: b.id,
                name: m.name,
                batchNumber: b.batchNumber,
                expiryDate: b.expiryDate,
                hsnCode: m.hsnCode,
                gstRate: 5,
                scheduleType: m.scheduleType,
                unitsPerPack: m.unitsPerPack,
                quantity: m.unitsPerPack,
                mrpPaise: b.mrpPaise,
                lineTotalPaise: b.mrpPaise,
                costPaise: b.purchasePricePaise);
          }()
      ];
      final total = lines.fold(0, (s, l) => s + l.lineTotalPaise);
      this.sales.add(_doc(SaleInvoice(
        id: 's$i',
        storeId: storeId,
        invoiceNumber: InvoiceNumber.format(at, sales - i),
        createdAt: at,
        createdBy: 'o',
        createdByName: 'Yash',
        customerName: i % 3 == 0 ? 'Ramesh Patel' : SaleInvoice.walkIn,
        customerPhone: i % 3 == 0 ? '98765${10000 + i % 400}' : '',
        paymentMode: i.isEven ? PaymentMode.cash : PaymentMode.upi,
        lines: lines,
        slabs: const [],
        grossPaise: total,
        payablePaise: total,
      ).toMap()));
    }
    for (var i = 0; i < purchases; i++) {
      final b = stock[r.nextInt(stock.length)], m = byId[b.medicineId]!;
      this.purchases.add(_doc(PurchaseRecord(
        id: 'p$i',
        storeId: storeId,
        medicineId: m.id,
        medicineName: m.name,
        batchId: b.id,
        batchNumber: b.batchNumber,
        expiryDate: b.expiryDate,
        unitsPerPack: m.unitsPerPack,
        quantity: b.quantity,
        purchasePricePaise: b.purchasePricePaise,
        mrpPaise: b.mrpPaise,
        supplierName: 'Ankur Distributors',
        supplierInvoiceNumber: 'A-${i ~/ 9}',
        createdAt: now.subtract(Duration(minutes: i * 120)),
        createdBy: 'o',
        createdByName: 'Yash',
      ).toMap()));
    }
  }

  static Map<String, dynamic> _doc(Map<String, dynamic> m) => _stored(m)! as Map<String, dynamic>;

  final medicines = <String, Map<String, dynamic>>{};
  final batches = <String, Map<String, dynamic>>{};
  final sales = <Map<String, dynamic>>[];
  final purchases = <Map<String, dynamic>>[];
  final changed = StreamController<String>.broadcast();

  Stream<T> _live<T>(String what, T Function() read) => Stream<T>.multi((c) {
        c.add(read());
        final sub = changed.stream.where((w) => w == what).listen((_) => c.add(read()));
        c.onCancel = sub.cancel;
      });

  @override
  Stream<List<Medicine>> watchMedicines() => _live('medicines', () => [for (final d in medicines.values) Medicine.fromMap(_read(d))]
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())));
  @override
  Stream<List<Batch>> watchBatches() => _live('batches', () => [for (final d in batches.entries) _made[d.key] ??= Batch.fromMap(_read(d.value))]);
  final _made = <String, Batch>{};
  final _bills = <String, SaleInvoice>{};
  @override
  Stream<List<SaleInvoice>> watchRecentSales({int limit = 300}) =>
      _live('sales', () => [for (final d in sales.take(limit)) _bills[d['id'] as String] ??= SaleInvoice.fromMap(_read(d))]);
  @override
  Stream<List<PurchaseRecord>> watchRecentPurchases({int limit = 200}) =>
      _live('purchases', () => [for (final d in purchases.take(limit)) PurchaseRecord.fromMap(_read(d))]);

  /// 300 at a time, each lot after a trip to the server, as in the store.
  @override
  Future<HistoryPage<SaleInvoice>> readSales(DateTime from, DateTime to) async {
    final items = <SaleInvoice>[];
    for (var i = 0; i < sales.length; i += 300) {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      for (final d in sales.skip(i).take(300)) {
        final at = (d['createdAt'] as Timestamp).toDate();
        if (!at.isBefore(from) && at.isBefore(to)) items.add(SaleInvoice.fromMap(_read(d)));
      }
    }
    return (items: items, fromServer: true);
  }

  @override
  Stream<SaleInvoice?> watchSale(String id) => _live('sales', () {
        final d = sales.where((s) => s['id'] == id).firstOrNull;
        return d == null ? null : SaleInvoice.fromMap(_read(d));
      });
  @override
  Future<List<PurchaseRecord>> purchasesOf(String medicineId) async =>
      [for (final d in purchases) if (d['medicineId'] == medicineId) PurchaseRecord.fromMap(_read(d))];

  @override
  Future<SaleInvoice> checkout(CheckoutRequest request) async {
    final now = DateTime.now();
    final b = {for (final l in request.lines) l.batchId: Batch.fromMap(_read(batches[l.batchId]!))};
    final m = {for (final x in b.values) x.medicineId: Medicine.fromMap(_read(medicines[x.medicineId]!))};
    final plan = CheckoutEngine.plan(request: request, medicines: m, batches: b, now: now);
    final sale = SaleInvoice(
      id: request.saleId!,
      storeId: storeId,
      invoiceNumber: InvoiceNumber.format(now, sales.length + 1),
      createdAt: now,
      createdBy: 'o',
      createdByName: 'Yash',
      customerName: SaleInvoice.walkIn,
      customerPhone: '',
      paymentMode: request.paymentMode,
      lines: plan.lines,
      slabs: plan.summary.slabs,
      grossPaise: plan.summary.grossPaise,
      payablePaise: plan.summary.payablePaise,
    );
    await Future<void>.delayed(const Duration(milliseconds: 60)); // the internet
    for (final e in plan.newBatchQuantities.entries) {
      batches[e.key]!['quantity'] = e.value;
      _made.remove(e.key);
    }
    sales.insert(0, _doc(sale.toMap()));
    changed
      ..add('batches')
      ..add('sales');
    return sale;
  }
}

final _tick = ValueNotifier<int>(0);

/// What it costs to put the page on the screen as it stands, again and again.
Future<void> standing(String name) async {
  await settle(1200);
  _frames.clear();
  for (var i = 0; i < 20; i++) {
    _tick.value++;
    await settle(70);
  }
  await settle(1100);
  final r = [for (final f in _frames) f.rasterDuration.inMicroseconds / 1000]..sort();
  say('standing: ${name.padRight(22)} frames ${r.length.toString().padLeft(3)}  raster usual ${r.isEmpty ? '-' : r[r.length ~/ 2].toStringAsFixed(1)} ms');
}

/// Collects frames; each step reports its own.
final _frames = <FrameTiming>[];

Future<void> settle(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

Future<void> step(String name, Future<void> Function() work, {int after = 700}) async {
  await settle(300);
  final from = dev.Timeline.now;
  await work();
  await settle(after);
  final till = dev.Timeline.now;
  await settle(1150); // timings come in once a second
  final mine = _frames
      .where((f) => f.timestampInMicroseconds(FramePhase.buildStart) >= from && f.timestampInMicroseconds(FramePhase.buildStart) <= till)
      .toList();
  double ms(Duration d) => d.inMicroseconds / 1000;
  final build = [for (final f in mine) ms(f.buildDuration)]..sort(), raster = [for (final f in mine) ms(f.rasterDuration)]..sort();
  String part(List<double> v) => v.isEmpty
      ? '   -'
      : 'avg ${(v.reduce((a, b) => a + b) / v.length).toStringAsFixed(1).padLeft(5)}  max ${v.last.toStringAsFixed(1).padLeft(6)}  sum ${v.reduce((a, b) => a + b).toStringAsFixed(0).padLeft(5)}';
  final late = mine.where((f) => ms(f.totalSpan) > 34).length;
  say('${name.padRight(26)} ${((till - from) / 1000).toStringAsFixed(0).padLeft(6)} ms  frames ${mine.length.toString().padLeft(4)}'
      '  UI ${part(build)}  | raster ${part(raster)}  | late $late');
}

/// The clock on the wall, for when it began outside the app.
int wall(int timeline) => DateTime.now().microsecondsSinceEpoch - (dev.Timeline.now - timeline);

Future<void> main() async {
  final t0 = dev.Timeline.now;
  final launched = int.tryParse(env['SPEED_START'] ?? '');
  if (launched != null) say('from the click to the first line of the app ${wall(t0) ~/ 1000 - launched} ms');
  ShopBinding.ensureInitialized();
  final look = Appearance(palette: AppPalette.fromName(env['PLACE'] ?? 'christmas'), motion: env['STILL'] != '1');
  final gz = await rootBundle.load('assets/catalogue/india.tsv.gz');
  final aliases = await rootBundle.loadString('assets/catalogue/aliases.tsv');
  final india = await compute(IndiaCatalogue.fromAssets, (gz.buffer.asUint8List(gz.offsetInBytes, gz.lengthInBytes), aliases));
  final chosen = <String, Medicine>{};
  for (final w in 'para amox cefi pan dolo azith met telm amlo ator rosu gli vild mont levo cet ibu diclo ace ome rab dom ond fol cal vit iron zinc multi cough syrup cream gel drops inj insu losa olme cilni bis neb thyr pred deri ket clot luli terb fluc acyc dox cipro oflo norf nitro cefu cefp clav moxi'.split(' ')) {
    for (final e in india.search(w, limit: 40)) {
      if (chosen.length < number('MEDICINES', 1500)) chosen[e.medicine.id] = e.medicine.copyWith(storeId: 'shop', scheduleType: ScheduleType.fromString('H'));
    }
  }
  final repo = ShopRepository(chosen.values.toList(), sales: number('SALES', 4000), purchases: number('PURCHASES', 1500));
  say('data: ${repo.medicines.length} medicines, ${repo.batches.length} batches, ${repo.sales.length} bills, ${repo.purchases.length} receipts; seeded in ${(dev.Timeline.now - t0) ~/ 1000} ms');

  WidgetsBinding.instance.addTimingsCallback(_frames.addAll);
  if (env['CLOCK'] != '0') SceneClock.instance.start();
  final start = dev.Timeline.now;
  runApp(ProviderScope(
    overrides: [
      repositoryProvider.overrideWithValue(repo),
      appearanceProvider.overrideWith((ref) => AppearanceNotifier(look)),
    ],
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(children: [
        const MedBillsApp(),
        Positioned(
          right: 0,
          bottom: 0,
          child: ValueListenableBuilder(
              valueListenable: _tick, builder: (_, t, _) => ColoredBox(color: Color(t.isEven ? 0xFFFF0000 : 0xFF0000FF), child: const SizedBox(width: 3, height: 3))),
        ),
      ]),
    ),
  ));
  await WidgetsBinding.instance.endOfFrame;
  say('first frame after ${(dev.Timeline.now - start) / 1000} ms');
  await settle(2500);
  String slowest(Duration Function(FrameTiming f) of) =>
      ([for (final f in _frames) of(f).inMicroseconds / 1000]..sort()).reversed.take(4).map((x) => x.toStringAsFixed(0)).join(' ');
  say('opening: on the screen after ${(_frames.first.timestampInMicroseconds(FramePhase.rasterFinish) - start) ~/ 1000} ms; '
      '${_frames.length} frames, slowest UI ${slowest((f) => f.buildDuration)}, raster ${slowest((f) => f.rasterDuration)} ms');

  final tester = LiveWidgetController(WidgetsBinding.instance);
  final app = ProviderScope.containerOf(tester.element(find.byType(HomeShell)));
  final steps = (env['STEPS'] ?? '').split(',').where((s) => s.isNotEmpty).toSet();
  Future<void> run(String name, Future<void> Function() work, {int after = 700}) async {
    if (steps.isEmpty || steps.any(name.startsWith)) await step(name, work, after: after);
  }

  Future<void> typing(String words) async {
    final field = tester.state<EditableTextState>(find.byType(EditableText).first);
    for (var i = 1; i <= words.length; i++) {
      keepStill(); // as a key does
      field.userUpdateTextEditingValue(
          TextEditingValue(text: words.substring(0, i), selection: TextSelection.collapsed(offset: i)), SelectionChangedCause.keyboard);
      await settle(110);
    }
  }

  void tab(int i) => app.read(homeTabProvider.notifier).state = i;
  if (steps.contains('standing')) {
    // Kept still, as while somebody works.
    final still = Timer.periodic(const Duration(seconds: 1), (_) => keepStill());
    await standing('empty bill');
    await typing('para');
    await standing('search results');
    tester.state<EditableTextState>(find.byType(EditableText).first).userUpdateTextEditingValue(TextEditingValue.empty, SelectionChangedCause.keyboard);
    final some = app.read(stockIndexProvider).value!.values.where((s) => s.sellableUnits > 0).take(5);
    for (final s in some) {
      app.read(cartProvider.notifier).addMedicine(s.medicine, s.batches, 1);
    }
    await standing('five medicines');
    for (final (i, name) in const ['Billing', 'Scan', 'Stock', 'Bills', 'Purchases', 'Payments', 'Returns', 'Reports', 'Settings'].indexed) {
      if (i == 0) continue;
      tab(i);
      await standing(name);
    }
    still.cancel();
    exit(0);
  }
  await run('empty bill, nothing done', () => settle(4000), after: 0);
  await run('typing a medicine', () => typing('paracetamol'));
  await run('clearing the search', () => typing(' ').then((_) async {
        tester.state<EditableTextState>(find.byType(EditableText).first).userUpdateTextEditingValue(TextEditingValue.empty, SelectionChangedCause.keyboard);
      }));
  await run('asking how many', () async {
    await typing('para');
    await tester.tap(find.byType(ListTile).first);
    await settle(500);
  });
  await run('and closing that', () async {
    Navigator.of(tester.element(find.byType(Dialog).first)).pop();
    await settle(100);
    tester.state<EditableTextState>(find.byType(EditableText).first).userUpdateTextEditingValue(TextEditingValue.empty, SelectionChangedCause.keyboard);
  });
  final stock = app.read(stockIndexProvider).value!.values.where((s) => (s.nextBatch?.quantity ?? 0) >= 4 * s.medicine.unitsPerPack && s.medicine.scheduleType.isSellable && !s.medicine.scheduleType.requiresRegisterEntry).toList();
  final cart = app.read(cartProvider.notifier);
  await run('five medicines on a bill', () async {
    for (final s in stock.take(5)) {
      keepStill();
      cart.addMedicine(s.medicine, s.batches, s.medicine.unitsPerPack);
      await settle(500);
    }
  });
  await run('a bill open, nothing done', () => settle(3000), after: 0);
  await run('quantity up five times', () async {
    for (var i = 0; i < 5; i++) {
      cart.setQuantity(i % 5, app.read(cartProvider).lines[i % 5].quantity + app.read(cartProvider).lines[i % 5].unitsPerPack, available: 100000);
      await settle(300);
    }
  });
  await run('complete the sale', () async {
    if (app.read(cartProvider).lines.isEmpty) return;
    await tester.tap(find.text('Complete sale').first);
    await settle(1500);
  });
  await run('next bill', () async {
    if (find.text('Next bill').evaluate().isEmpty) return;
    await tester.tap(find.text('Next bill').first);
    await settle(800);
  });
  final names = ['Billing', 'Scan', 'Stock', 'Bills', 'Purchases', 'Payments', 'Returns', 'Reports', 'Settings'];
  for (final i in const [2, 3, 4, 5, 6, 7, 8, 0]) {
    await run('open ${names[i]}', () async => tab(i), after: 900);
  }
  await run('another sale, all open', () async {
    for (final s in stock.skip(6).take(3)) {
      cart.addMedicine(s.medicine, s.batches, s.medicine.unitsPerPack);
    }
    await settle(500);
    await tester.tap(find.text('Complete sale').first);
    await settle(1500);
  });
  await run('and its next bill', () async {
    if (find.text('Next bill').evaluate().isEmpty) return;
    await tester.tap(find.text('Next bill').first);
    await settle(600);
  });
  await run('looking at a bill', () async {
    tab(3);
    await settle(600);
    await tester.tap(find.byType(ListTile).at(1));
    await settle(600);
  });
  await run('and closing it', () async {
    Navigator.of(tester.element(find.byType(InvoiceScreen))).pop();
    await settle(300);
  });
  await run('stock page, nothing done', () async {
    tab(2);
    await settle(4000);
  }, after: 0);
  await run('scrolling the stock', () async {
    await tester.fling(find.byWidgetPredicate((w) => w is ListView && w.scrollDirection == Axis.vertical).last, const Offset(0, -500), 3000);
    await settle(900);
    await tester.fling(find.byWidgetPredicate((w) => w is ListView && w.scrollDirection == Axis.vertical).last, const Offset(0, -500), 3000);
    await settle(900);
  });
  await run('mouse wheel over the stock', () async {
    final list = find.byWidgetPredicate((w) => w is ListView && w.scrollDirection == Axis.vertical).last;
    final at = tester.getCenter(list);
    for (var i = 0; i < 24; i++) {
      GestureBinding.instance.handlePointerEvent(PointerScrollEvent(kind: PointerDeviceKind.mouse, position: at, scrollDelta: Offset(0, i < 14 ? 100 : -100)));
      await settle(i % 6 == 5 ? 350 : 70);
    }
  });
  await run('stock, only what is low', () async {
    await tester.tap(find.byType(ChoiceChip).at(1));
    await settle(500);
    await tester.tap(find.byType(ChoiceChip).at(0));
    await settle(500);
  });
  await run('searching the stock', () async {
    final fields = find.byType(EditableText).evaluate().toList();
    final field = tester.state<EditableTextState>(find.byWidget(fields.first.widget));
    for (var i = 1; i <= 5; i++) {
      field.userUpdateTextEditingValue(TextEditingValue(text: 'panto'.substring(0, i)), SelectionChangedCause.keyboard);
      await settle(150);
    }
  });
  await run('a medicine of the stock', () async {
    await tester.tap(find.descendant(of: find.byType(ListView), matching: find.byType(ListTile)).hitTestable().first);
    await settle(900);
  });
  await run('and back to the stock', () async {
    Navigator.of(tester.element(find.byType(MedicineDetailScreen))).pop();
    await settle(400);
  });
  say('the picture goes on while somebody works: ${SceneClock.instance.easy.value}, step ${SceneClock.instance.step.inMilliseconds} ms');
  say('memory ${(ProcessInfo.currentRss / 1048576).round()} MB');
  exit(0);
}
