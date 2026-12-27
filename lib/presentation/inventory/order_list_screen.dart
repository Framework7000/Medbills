import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/models/purchase_record.dart';
import '../../domain/services/order_list.dart';
import '../../domain/services/pack_units.dart';
import '../../domain/services/stock_summary.dart';
import '../../state/providers.dart';
import '../scenery/top_bar.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';

/// The shortbook: what is out or running low, how much to order, grouped by
/// distributor, sent on WhatsApp in one tap.
class OrderListScreen extends ConsumerStatefulWidget {
  const OrderListScreen({super.key});

  @override
  ConsumerState<OrderListScreen> createState() => _OrderListScreenState();
}

class _OrderListScreenState extends ConsumerState<OrderListScreen> {
  /// Packs changed by hand (medicine id → packs; 0 = left out).
  final _packs = <String, int>{};

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    // Every bill of the last month: the latest 300 alone can be less than
    // that, and the order would come out too small.
    final sales = ref.watch(salesInProvider((
      from: DateTime(today.year, today.month, today.day - OrderList.salesDays),
      to: DateTime(today.year, today.month, today.day + 2),
    )));
    final stock = switch ((ref.watch(stockIndexProvider), sales)) {
      (final s, AsyncValue(hasValue: true)) => s,
      (_, AsyncValue(:final error?, :final stackTrace)) =>
        AsyncValue<Map<String, StockSummary>>.error(error, stackTrace ?? StackTrace.current),
      _ => const AsyncValue<Map<String, StockSummary>>.loading(),
    };
    final purchases = ref.watch(purchasesProvider).valueOrNull ?? const <PurchaseRecord>[];
    final shop = ref.watch(storeProvider).valueOrNull?.name ?? 'our shop';
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: const TopBar(title: Text('Order list')),
      body: PageBody(child: AsyncBody(
        value: stock,
        builder: (index) {
          final lines = OrderList.build(stock: index.values, sales: sales.requireValue.items, purchases: purchases, now: DateTime.now());
          if (lines.isEmpty) {
            return const EmptyState(
              icon: PhosphorIconsBold.checkCircle,
              title: 'Nothing to order',
              message: 'No medicine is out of stock or below its minimum.',
            );
          }
          final groups = OrderList.byDistributor([
            for (final l in lines) l.withPacks(_packs[l.medicine.id] ?? l.packs),
          ]);
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: ListView(
                padding: const EdgeInsets.all(Space.l),
                children: [
                  Text(
                    '${lines.length} medicine${lines.length == 1 ? '' : 's'} out or low · quantities from the last ${OrderList.salesDays} days of sales',
                    style: text.bodySmall?.copyWith(color: AppColors.muted),
                  ),
                  const SizedBox(height: Space.m),
                  for (final entry in groups.entries) ...[
                    _DistributorOrder(
                      distributor: entry.key,
                      lines: entry.value,
                      shop: shop,
                      onPacks: (id, packs) => setState(() => _packs[id] = packs),
                    ),
                    const SizedBox(height: Space.l),
                  ],
                ],
              ),
            ),
          );
        },
      )),
    );
  }
}

class _DistributorOrder extends StatelessWidget {
  const _DistributorOrder({required this.distributor, required this.lines, required this.shop, required this.onPacks});
  final String distributor;
  final List<OrderLine> lines;
  final String shop;
  final void Function(String medicineId, int packs) onPacks;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final chosen = lines.where((l) => l.packs > 0).toList();
    final message = OrderList.message(shopName: shop, distributor: distributor, lines: chosen);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.s, Space.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              distributor.isEmpty ? 'Distributor not known' : distributor,
              icon: PhosphorIconsBold.truck,
              trailing: Wrap(
                spacing: Space.xs,
                children: [
                  IconButton(
                    tooltip: 'Copy order',
                    icon: const Icon(PhosphorIconsBold.copy),
                    onPressed: chosen.isEmpty
                        ? null
                        : () async {
                            await Clipboard.setData(ClipboardData(text: message));
                            if (context.mounted) showMessage(context, 'Order copied.');
                          },
                  ),
                  FilledButton.tonalIcon(
                    key: ValueKey('send-order-$distributor'),
                    onPressed: chosen.isEmpty
                        ? null
                        : () => launchUrl(
                            Uri.parse('https://wa.me/?text=${Uri.encodeComponent(message)}'),
                            mode: LaunchMode.externalApplication,
                          ),
                    icon: const Icon(PhosphorIconsBold.whatsappLogo),
                    label: const Text('Send'),
                  ),
                ],
              ),
            ),
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.xs),
                child: Row(
                  children: [
                    MedicineIcon(name: l.medicine.name, packLabel: l.medicine.packSizeLabel, size: 32),
                    const SizedBox(width: Space.m),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l.medicine.name,
                            style: text.bodyLarge?.copyWith(color: l.packs == 0 ? AppColors.muted : null),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${l.haveUnits == 0 ? 'Out of stock' : 'Left ${PackUnits.describeFor(l.haveUnits, l.unitsPerPack, l.medicine.packSizeLabel)}'}'
                            ' · sold ${l.soldUnits == 0 ? '0' : PackUnits.describeFor(l.soldUnits, l.unitsPerPack, l.medicine.packSizeLabel)}'
                            '${l.medicine.packSizeLabel.isEmpty ? '' : ' · ${l.medicine.packSizeLabel}'}',
                            style: text.bodySmall?.copyWith(
                              color: l.haveUnits == 0 ? AppColors.danger : AppColors.muted,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    Container(
                      height: 34,
                      decoration: BoxDecoration(
                        color: AppColors.scaffold,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          tooltip: 'One pack less',
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          padding: EdgeInsets.zero,
                          iconSize: 16,
                          color: AppColors.primary,
                          icon: const Icon(PhosphorIconsBold.minus),
                          onPressed: l.packs == 0 ? null : () => onPacks(l.medicine.id, l.packs - 1),
                        ),
                        SizedBox(
                          width: 32,
                          child: RollingText('${l.packs}', textAlign: TextAlign.center, style: text.titleSmall),
                        ),
                        IconButton(
                          tooltip: 'One pack more',
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          padding: EdgeInsets.zero,
                          iconSize: 16,
                          color: AppColors.primary,
                          icon: const Icon(PhosphorIconsBold.plus),
                          onPressed: () => onPacks(l.medicine.id, l.packs + 1),
                        ),
                      ]),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
