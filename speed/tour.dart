// Walks through the app on a phone, page by page, and stands still at each for
// a photo: `android_tour.sh` takes them on an Android emulator. The shop is the
// one of the web demo and exists only here.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' show LiveWidgetController, find;
import 'package:nuskha_pms/presentation/app.dart';
import 'package:nuskha_pms/presentation/home_shell.dart';
import 'package:nuskha_pms/presentation/inventory/inventory_screen.dart' show MedicineDetailScreen;
import 'package:nuskha_pms/presentation/sales/invoice_view.dart' show InvoiceScreen;
import 'package:nuskha_pms/presentation/scan/scan_billing.dart' show PhoneStartup;
import 'package:nuskha_pms/presentation/scenery/scenery.dart';
import 'package:nuskha_pms/presentation/widgets/wheel_glide.dart';
import 'package:nuskha_pms/state/appearance.dart';
import 'package:nuskha_pms/state/providers.dart';

Future<void> settle(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

Future<void> main() async {
  ShopBinding.ensureInitialized();
  SceneClock.instance.start();
  // The camera comes last: an emulator's may not work at all.
  PhoneStartup.scannerFirst = false;
  runApp(ProviderScope(
    overrides: [appearanceProvider.overrideWith((ref) => AppearanceNotifier(const Appearance()))],
    child: const MedBillsApp(),
  ));
  // An emulator that has just started takes its time.
  await settle(3000);
  for (var i = 0; i < 60 && find.byType(HomeShell).evaluate().isEmpty; i++) {
    await settle(1000);
  }
  await settle(4000);
  final tester = LiveWidgetController(WidgetsBinding.instance);

  /// Time for a photo of what is there now.
  Future<void> photo(String name) async {
    await settle(1600);
    // ignore: avoid_print
    print('tour: $name');
    await settle(4200);
  }

  Future<void> page(String label) async {
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)));
    await settle(500);
  }

  Future<void> back(Type screen) async {
    Navigator.of(tester.element(find.byType(screen).last)).pop();
    await settle(700);
  }

  try {
    final app = ProviderScope.containerOf(tester.element(find.byType(HomeShell)));
    await page('Billing');
    for (final (i, palette) in [for (final p in AppPalette.values) if (p.place != null) p].indexed) {
      app.read(appearanceProvider.notifier).setPalette(palette);
      await settle(1500);
      await photo('${i + 10}-billing-${palette.name}');
    }
    final stock = app
        .read(stockIndexProvider)
        .value!
        .values
        .where((s) => s.sellableUnits > 20 && s.medicine.scheduleType.isSellable && !s.medicine.scheduleType.requiresRegisterEntry)
        .toList();
    final cart = app.read(cartProvider.notifier);
    app.read(appearanceProvider.notifier).setPalette(AppPalette.christmas);
    for (final s in stock.take(3)) {
      cart.addMedicine(s.medicine, s.batches, s.medicine.unitsPerPack);
      await settle(400);
    }
    await photo('20-bill');
    await tester.tap(find.text('Checkout'));
    await photo('21-checkout');
    await tester.tap(find.text('Complete sale').last);
    await settle(1500);
    await photo('22-sale-complete');
    await back(InvoiceScreen);
    app.read(appearanceProvider.notifier).setPalette(AppPalette.forest);
    await page('Stock');
    await photo('30-stock');
    await tester.tap(find.descendant(of: find.byType(ListView), matching: find.byType(ListTile)).hitTestable().at(1));
    await settle(700);
    await photo('31-medicine');
    await back(MedicineDetailScreen);
    await page('Bills');
    await photo('32-bills');
    await page('More');
    await photo('33-more');
    for (final (i, label) in const ['Returns', 'Reports', 'Purchases', paymentsLabel, 'Settings'].indexed) {
      await tester.tap(find.descendant(of: find.byType(ListTile), matching: find.text(label)).hitTestable());
      await settle(900);
      await photo('${40 + i}-${label.split(' ').last.toLowerCase()}');
      await tester.tap(find.byType(BackButton).hitTestable().last);
      await settle(500);
    }
    // A plain colour, without a picture.
    app.read(appearanceProvider.notifier).setPalette(AppPalette.green);
    await page('Billing');
    await photo('50-billing-plain');
    await page('Scan');
    await photo('60-scan');
    await tester.tap(find.text('Smart Scan'));
    await settle(9000);
    await photo('61-camera');
  } catch (e) {
    // ignore: avoid_print
    print('tour: stopped, $e');
  }
  // ignore: avoid_print
  print('tour: done');
}
