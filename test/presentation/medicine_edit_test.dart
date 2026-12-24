import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/presentation/inventory/medicine_edit_dialog.dart';
import 'package:nuskha_pms/presentation/theme.dart';
import 'package:nuskha_pms/state/providers.dart';

import '../support/fixtures.dart';
import '../support/lossy_repository.dart';

void main() {
  for (final size in const [Size(390, 844), Size(1366, 768)]) {
    group('${size.width.round()} wide', () {
      late LossyRepository repo;

      Future<void> settle(WidgetTester tester) async {
        for (var i = 0; i < 4; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
          await tester.pump(const Duration(milliseconds: 350));
        }
      }

      /// Dolo: 12 strips of 10 in stock, to be ordered again below 25 tablets.
      Future<void> open(WidgetTester tester) async {
        repo = LossyRepository();
        await repo.receiveStock(receipt(medicine('dolo', unitsPerPack: 10).copyWith(minStock: 25), packs: 12));
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(repo),
            currentUserProvider.overrideWithValue(testUser),
            clockProvider.overrideWith((ref) => Stream.value(DateTime.now())),
          ],
          child: MaterialApp(
            theme: buildTheme(),
            home: Consumer(
              builder: (context, ref, _) {
                final stock = ref.watch(stockIndexProvider).valueOrNull?['dolo'];
                return Scaffold(
                  body: Center(
                    child: stock == null
                        ? null
                        : TextButton(
                            onPressed: () => showMedicineEditor(context, initial: stock.medicine),
                            child: const Text('edit'),
                          ),
                  ),
                );
              },
            ),
          ),
        ));
        await settle(tester);
        await tester.tap(find.text('edit'));
        await settle(tester);
      }

      Future<(int units, int stock, int min)> onRecord() async {
        final m = (await repo.watchMedicines().first).single;
        final b = (await repo.watchBatches().first).single;
        return (m.unitsPerPack, b.quantity, m.minStock);
      }

      Future<void> repack(WidgetTester tester, String units) async {
        final field = find.widgetWithText(TextFormField, 'Units per pack');
        await tester.ensureVisible(field);
        await tester.enterText(field, units);
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await settle(tester);
      }

      testWidgets('another pack size: the packs on the shelf are right', (tester) async {
        await open(tester);
        await repack(tester, '15');
        expect(find.text('In stock: 12 × 10. What is right on the shelf?'), findsOneWidget);
        expect(find.text('Stock becomes 12 × 15'), findsOneWidget);
        expect(find.text('Stock becomes 8 × 15'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('same-packs')));
        await settle(tester);
        expect(await tester.runAsync(onRecord), (15, 180, 45));
        expect(find.byType(AlertDialog), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('another pack size: the tablets are right', (tester) async {
        await open(tester);
        await repack(tester, '15');
        await tester.tap(find.byKey(const ValueKey('same-units')));
        await settle(tester);
        expect(await tester.runAsync(onRecord), (15, 120, 45));
        expect(tester.takeException(), isNull);
      });

      testWidgets('another pack size: going back changes nothing', (tester) async {
        await open(tester);
        await repack(tester, '15');
        await tester.tap(find.text('Cancel').last);
        await settle(tester);
        expect(find.text('Units per pack'), findsOneWidget, reason: 'still editing');
        expect(await tester.runAsync(onRecord), (10, 120, 25));
      });

      testWidgets('anything else is saved without a question, and the reorder level stays as it was', (tester) async {
        await open(tester);
        final shelf = find.widgetWithText(TextFormField, 'Shelf / rack');
        await tester.ensureVisible(shelf);
        await tester.enterText(shelf, 'C-3');
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await settle(tester);
        expect(find.byType(AlertDialog), findsNothing);
        expect(await tester.runAsync(onRecord), (10, 120, 25));
        expect((await tester.runAsync(() async => (await repo.watchMedicines().first).single))!.shelfLocation, 'C-3');
      });
    });
  }
}
