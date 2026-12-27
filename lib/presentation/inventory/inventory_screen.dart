import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../domain/models/batch.dart';
import '../../domain/models/purchase_record.dart';
import '../../domain/models/sale_invoice.dart';
import '../../domain/services/billing_calculator.dart';
import '../../domain/services/medicine_ledger.dart';
import '../../domain/services/pack_units.dart';
import '../../domain/services/stock_summary.dart';
import '../../state/providers.dart';
import '../sales/invoice_view.dart';
import '../scenery/top_bar.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import 'batch_edit_dialog.dart';
import 'medicine_edit_dialog.dart';
import 'order_list_screen.dart';
import 'stock_adjust_dialog.dart';

enum _Filter {
  all('All'),
  low('Low'),
  out('Out of stock'),
  expiring('Expiring ≤ 90 days'),
  expired('Expired'),
  unclassified('Unclassified');

  const _Filter(this.label);
  final String label;

  bool matches(StockSummary s) => switch (this) {
    _Filter.all => true,
    _Filter.low => s.isLowStock,
    _Filter.out => s.isOutOfStock,
    _Filter.expiring => s.hasExpiringSoon,
    _Filter.expired => s.hasExpiredStock,
    _Filter.unclassified => !s.medicine.scheduleType.isSellable,
  };
}

class InventoryScreen extends ConsumerStatefulWidget {
  const InventoryScreen({super.key});

  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen> {
  final _query = TextEditingController();
  _Filter _filter = _Filter.all;

  /// How many each filter shows, counted once for each change of the stock.
  Map<String, StockSummary>? _counted;
  Map<_Filter, int> _counts = const {};

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(stockIndexProvider);
    return Scaffold(
      appBar: TopBar(
        title: const Text('Stock'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: Space.s),
            child: TextButton.icon(
              key: const ValueKey('order-list'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const OrderListScreen())),
              icon: const Icon(PhosphorIconsBold.clipboardText),
              label: const Text('Order list'),
            ),
          ),
        ],
      ),
      body: PageBody(child: AsyncBody<Map<String, StockSummary>>(
        value: index,
        builder: (index) {
          final q = _query.text.trim().toLowerCase();
          // They come by name already.
          final all = index.values;
          final shown = [
            for (final s in all)
              if (_filter.matches(s) && (q.isEmpty || s.searchKey.contains(q) || s.medicine.shelfLocation.toLowerCase() == q)) s,
          ];
          if (!identical(_counted, index)) {
            _counted = index;
            _counts = {for (final f in _Filter.values) f: all.where(f.matches).length};
          }
          int count(_Filter f) => _counts[f]!;

          final manager = ref.watch(currentUserProvider)?.role.canManageStock ?? false;
          return Column(
            children: [
              if (manager) _StockValueBar(value: ref.watch(stockValueProvider)),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, 0),
                child: SearchBox(
                  controller: _query,
                  hint: 'Name, generic, maker or shelf',
                  onChanged: (_) => setState(() {}),
                ),
              ),
              SizedBox(
                height: 56,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
                  children: [
                    for (final f in _Filter.values)
                      Padding(
                        padding: const EdgeInsets.only(right: Space.s),
                        child: ChoiceChip(
                          label: Text('${f.label} (${count(f)})'),
                          selected: _filter == f,
                          onSelected: (_) => setState(() => _filter = f),
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(),
              Expanded(
                child: shown.isEmpty
                      ? EmptyState(
                          icon: PhosphorIconsBold.package,
                          title: all.isEmpty ? 'No medicines in stock yet' : 'Nothing here',
                          message: all.isEmpty ? 'Owners and pharmacists receive stock from Purchases.' : null,
                        )
                      : Arrivals(
                          on: _filter,
                          child: ListView.separated(
                            // Each filter starts at its top.
                            key: ValueKey(_filter),
                            itemCount: shown.length,
                            separatorBuilder: (_, _) => const Divider(indent: Space.l, endIndent: Space.l),
                            itemBuilder: (context, i) => Arrive(turn: i, child: _StockTile(stock: shown[i])),
                          ),
                        ),
              ),
            ],
          );
        },
      )),
    );
  }
}

/// How much money is sitting on the shelves, at cost and at MRP.
class _StockValueBar extends StatelessWidget {
  const _StockValueBar({required this.value});
  final InventoryValue value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget tile(String label, int paise, {Color? color}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.labelMedium?.copyWith(color: Colors.white.withValues(alpha: 0.8))),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            // Counts up to the figure when the card appears.
            child: CountUpAmount(
              paise,
              style: text.titleLarge?.copyWith(color: color ?? Colors.white, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    return Container(
      key: const ValueKey('stock-value'),
      margin: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, 0),
      padding: const EdgeInsets.all(Space.l),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primary, AppColors.sheen],
        ),
        boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.14), blurRadius: 24, offset: const Offset(0, 4))],
      ),
      child: Row(
        children: [
          const Icon(PhosphorIconsBold.coins, color: Colors.white, size: 28),
          const SizedBox(width: Space.l),
          // The figures stand on one line, however many lines a label takes,
          // and never run into each other on a narrow phone.
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: Space.m,
              children: [
                tile('Stock value (cost)', value.costPaise),
                tile('At MRP', value.mrpPaise),
                if (value.expiredCostPaise > 0)
                  tile('Expired', value.expiredCostPaise, color: const Color(0xFFFFC9C4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StockTile extends StatelessWidget {
  const _StockTile({required this.stock});
  final StockSummary stock;

  @override
  Widget build(BuildContext context) {
    final m = stock.medicine;
    final text = Theme.of(context).textTheme;
    final next = stock.nextBatch;
    return ListTile(
      onTap: () =>
          Navigator.of(context).push(TravelRoute.to<void>(context, (_) => MedicineDetailScreen(medicineId: m.id))),
      // The icon travels to the medicine's own page.
      leading: Hero(tag: 'medicine-${m.id}', child: MedicineIcon(name: m.name, packLabel: m.packSizeLabel)),
      title: Row(
        children: [
          Flexible(child: Text(m.name, maxLines: 2, overflow: TextOverflow.ellipsis, textWidthBasis: TextWidthBasis.longestLine)),
          const SizedBox(width: Space.s),
          ScheduleBadge(m.scheduleType),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [m.manufacturer, m.packSizeLabel, m.shelfLocation].where((t) => t.isNotEmpty).join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: Space.xs),
          StockFlags(stock),
        ],
      ),
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 140),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              PackUnits.describeFor(stock.sellableUnits, m.unitsPerPack, m.packSizeLabel),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.titleSmall,
            ),
            if (next != null)
              Text(
                'Exp ${DateFormat('MM/yy').format(next.expiryDate)}',
                style: text.bodySmall?.copyWith(
                  color: next.daysToExpiry(stock.asOf) <= StockSummary.expiringSoonDays
                      ? AppColors.warning
                      : AppColors.muted,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class MedicineDetailScreen extends ConsumerWidget {
  const MedicineDetailScreen({super.key, required this.medicineId});
  final String medicineId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stock = ref.watch(stockIndexProvider).valueOrNull?[medicineId];
    final user = ref.watch(currentUserProvider);
    final manager = user?.role.canManageStock ?? false;
    final text = Theme.of(context).textTheme;
    if (stock == null) {
      return const Scaffold(
        appBar: TopBar(),
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final m = stock.medicine;
    String rate(double r) => r.toStringAsFixed(0);

    return Scaffold(
      appBar: TopBar(
        title: Text(m.name, overflow: TextOverflow.ellipsis),
        actions: [
          if (manager)
            IconButton(
              tooltip: 'Edit medicine',
              icon: const Icon(PhosphorIconsBold.pencilSimple),
              onPressed: () => showMedicineEditor(context, initial: m),
            ),
        ],
      ),
      body: PageBody(child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: ListView(
              padding: const EdgeInsets.all(Space.l),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.l),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Hero(tag: 'medicine-${m.id}', child: MedicineIcon(name: m.name, packLabel: m.packSizeLabel, size: 36)),
                          const SizedBox(width: Space.m),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(m.genericName, style: text.bodyLarge),
                              Text('${m.manufacturer} · ${m.type}',
                                  style: text.bodyMedium?.copyWith(color: AppColors.muted)),
                              const SizedBox(height: Space.xs),
                              Wrap(
                                spacing: Space.s,
                                runSpacing: Space.xs,
                                children: [ScheduleBadge(m.scheduleType), StockFlags(stock)],
                              ),
                            ]),
                          ),
                        ]),
                        const Divider(height: Space.xl),
                        _InColumns([
                          AmountRow('Pack', '${m.packSizeLabel} (${m.unitsPerPack} unit${m.unitsPerPack == 1 ? '' : 's'})'),
                          AmountRow('Schedule', m.scheduleType.label),
                          AmountRow('GST / HSN', '${rate(m.gstRate)}% / ${m.hsnCode}'),
                          AmountRow('Sellable stock', PackUnits.describeFor(stock.sellableUnits, m.unitsPerPack, m.packSizeLabel)),
                          AmountRow('Reorder below', PackUnits.describeFor(m.minStock, m.unitsPerPack, m.packSizeLabel)),
                          if (m.shelfLocation.isNotEmpty) AmountRow('Shelf', m.shelfLocation),
                          if ((m.barcode ?? '').isNotEmpty) AmountRow('Barcode', m.barcode!),
                        ]),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Space.l),
                Text('Batches (nearest expiry first)', style: text.titleMedium),
                const SizedBox(height: Space.s),
                if (stock.batches.isEmpty)
                  const Card(
                    child: Padding(padding: EdgeInsets.all(Space.l), child: Text('No batches received yet.')),
                  ),
                for (final b in stock.batches) ...[
                  _BatchCard(batch: b, unitsPerPack: m.unitsPerPack, packLabel: m.packSizeLabel, asOf: stock.asOf, manager: manager),
                  const SizedBox(height: Space.s),
                ],
                const SizedBox(height: Space.l),
                _StockStory(stock: stock, manager: manager),
              ],
            ),
          ),
        ),
      )),
    );
  }
}

/// Label-and-value rows: two columns where there is room, so a value is
/// never a long way from its label.
class _InColumns extends StatelessWidget {
  const _InColumns(this.rows);
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        if (box.maxWidth < 640) return Column(children: rows);
        final half = (rows.length / 2).ceil();
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Column(children: rows.sublist(0, half))),
          const SizedBox(width: Space.xl * 2),
          Expanded(child: Column(children: rows.sublist(half))),
        ]);
      });
}

class _BatchCard extends ConsumerWidget {
  const _BatchCard({required this.batch, required this.unitsPerPack, required this.packLabel, required this.asOf, required this.manager});
  final Batch batch;
  final int unitsPerPack;
  final String packLabel;
  final DateTime asOf;
  final bool manager;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final expired = batch.isExpiredAt(asOf);
    final days = batch.daysToExpiry(asOf);
    // Double-click (PC) on the batch edits its dates and prices.
    return DoubleClickArea(
      onDoubleClick: manager
          ? () => showDialog<void>(
              context: context,
              builder: (_) => BatchEditDialog(batch: batch),
            )
          : null,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.s, Space.m),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: Space.s,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(batch.batchNumber, style: text.titleSmall),
                        if (expired)
                          const Pill('Expired', foreground: AppColors.danger, background: AppColors.dangerContainer)
                        else if (days <= StockSummary.expiringSoonDays)
                          Pill(
                            '$days day${days == 1 ? '' : 's'} left',
                            foreground: AppColors.warning,
                            background: AppColors.warningContainer,
                          ),
                        if (batch.isBlocked)
                          const Pill('Blocked', foreground: AppColors.danger, background: AppColors.dangerContainer),
                      ],
                    ),
                    const SizedBox(height: Space.xs),
                    Text(
                      'Received ${DateFormat('d MMM yyyy').format(batch.createdAt)} · Exp ${DateFormat('MMM yyyy').format(batch.expiryDate)}',
                      style: text.bodySmall?.copyWith(color: AppColors.muted),
                    ),
                    Text(
                      'MRP ${formatRupees(batch.mrpPaise)}'
                      '${manager ? ' · cost ${formatRupees(batch.purchasePricePaise)} · margin ${_margin(batch)}' : ''}',
                      style: text.bodySmall?.copyWith(color: AppColors.muted),
                    ),
                    const SizedBox(height: Space.xs),
                    if (manager)
                      Tooltip(
                        message: 'Change stock (count, empty, more or less)',
                        child: ActionChip(
                          key: ValueKey('stock-${batch.id}'),
                          avatar: const Icon(PhosphorIconsBold.pencilSimple, size: 16),
                          label: Text(PackUnits.describeFor(batch.quantity, unitsPerPack, packLabel), style: text.titleSmall),
                          onPressed: () => showStockAdjustDialog(context, batch, unitsPerPack),
                        ),
                      )
                    else
                      Text(PackUnits.describeFor(batch.quantity, unitsPerPack, packLabel), style: text.bodyMedium),
                  ],
                ),
              ),
              if (manager)
                IconButton(
                  tooltip: 'Edit dates and prices',
                  icon: const Icon(PhosphorIconsBold.pencilSimple),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => BatchEditDialog(batch: batch),
                  ),
                ),
              if (manager)
                TextButton(
                  onPressed: () async {
                    try {
                      await ref.read(repositoryProvider)!.setBatchBlocked(batch.id, !batch.isBlocked);
                    } catch (e) {
                      if (context.mounted) showMessage(context, friendlyError(e), error: true);
                    }
                  },
                  child: Text(batch.isBlocked ? 'Unblock' : 'Block'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _margin(Batch batch) {
    if (batch.mrpPaise <= 0) return '—';
    final pct = (batch.mrpPaise - batch.purchasePricePaise) * 100 / batch.mrpPaise;
    return '${pct.toStringAsFixed(0)}%';
  }
}

/// The medicine's whole story: what came in (from whom, when), what went
/// out (bills, units, money), what came back, what is left. Every bill and
/// every receipt ever — nothing cut off — month by month; tap a month to
/// see just that month.
class _StockStory extends ConsumerStatefulWidget {
  const _StockStory({required this.stock, required this.manager});
  final StockSummary stock;
  final bool manager;

  @override
  ConsumerState<_StockStory> createState() => _StockStoryState();
}

class _StockStoryState extends ConsumerState<_StockStory> {
  /// The month shown (first day); null: all time.
  DateTime? _month;
  bool _allBills = false;
  bool _allReceipts = false;

  StockSummary get stock => widget.stock;
  bool get manager => widget.manager;

  /// How many entries and bills are listed before "Show all".
  static const _atFirst = 12;

  void _pick(DateTime? month) => setState(() {
        _month = month;
        _allBills = false;
        _allReceipts = false;
      });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final m = stock.medicine;
    final allTime = ref.watch(allTimeProvider);
    final salesPart = ref.watch(salesInProvider(allTime));
    final returnsPart = ref.watch(returnsInProvider(allTime));
    final sales = salesPart.whenData((p) => p.items);
    final returns = returnsPart.whenData((p) => p.items);
    final purchases = ref.watch(purchasesOfProvider(m.id));

    final failure = sales.error ?? returns.error ?? purchases.error;
    if (failure != null) {
      return Card(
        child: ListTile(
          leading: const Icon(PhosphorIconsBold.warningCircle, color: AppColors.warning),
          title: const Text('Could not load the full history'),
          subtitle: Text(friendlyError(failure)),
          trailing: TextButton(
            onPressed: () {
              refreshHistory(ref, allTime);
              refreshPurchasesOf(ref, m.id);
            },
            child: const Text('Try again'),
          ),
        ),
      );
    }
    if (!sales.hasValue || !returns.hasValue || !purchases.hasValue) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(Space.l),
          child: Row(children: [
            SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: Space.m),
            Expanded(child: Text('Reading every bill and every stock entry...')),
          ]),
        ),
      );
    }

    final everything = MedicineLedger.build(
      medicineId: m.id,
      purchases: purchases.value!,
      sales: sales.value!,
      returns: returns.value!,
    );
    final month = _month;
    final ledger = month == null
        ? everything
        : MedicineLedger.build(
            medicineId: m.id,
            purchases: purchases.value!,
            sales: sales.value!,
            returns: returns.value!,
            from: month,
            to: DateTime(month.year, month.month + 1),
          );
    final firstBill = everything.months.isEmpty
        ? null
        : sales.value!.where((s) => !s.isCancelled && s.lines.any((l) => l.medicineId == m.id)).fold<DateTime?>(
            null, (a, s) => a == null || s.createdAt.isBefore(a) ? s.createdAt : a);

    String units(int u) => u == 0 ? '0' : PackUnits.describeFor(u, m.unitsPerPack, m.packSizeLabel);
    final period = month == null ? 'All time' : DateFormat('MMMM yyyy').format(month);
    final figures = [
      _Figure(key: const ValueKey('ledger-in'), icon: PhosphorIconsBold.truck, label: 'Came in', value: units(ledger.receivedUnits),
          caption: [
            '${ledger.purchases.length} time${ledger.purchases.length == 1 ? '' : 's'}',
            if (ledger.freeUnits > 0) 'incl. ${units(ledger.freeUnits)} free',
          ].join(' · ')),
      _Figure(key: const ValueKey('ledger-sold'), icon: PhosphorIconsBold.receipt, label: 'Sold', value: units(ledger.soldUnits),
          caption: '${ledger.billCount} bill${ledger.billCount == 1 ? '' : 's'}'),
      if (manager)
        _Figure(key: const ValueKey('ledger-amount'), icon: PhosphorIconsBold.currencyInr, label: 'Business', value: formatRupees(ledger.soldPaise),
            caption: 'profit ${formatRupees(ledger.profitPaise)}'),
      _Figure(key: const ValueKey('ledger-returned'), icon: PhosphorIconsBold.arrowUUpLeft, label: 'Returned', value: units(ledger.returnedUnits)),
      _Figure(key: const ValueKey('ledger-left'), icon: PhosphorIconsBold.package, label: 'Left now', value: units(stock.sellableUnits),
          caption: stock.batches.length == 1
              ? '1 batch'
              : '${stock.batches.where((b) => b.quantity > 0).length} of ${stock.batches.length} batches'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Stock story', style: text.titleMedium),
        if (!salesPart.value!.complete || !returnsPart.value!.complete) ...[
          const SizedBox(height: Space.xs),
          OfflineNote(onRetry: () => refreshHistory(ref, allTime)),
        ],
        const SizedBox(height: Space.s),
        // Pick a month, or all time.
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: Space.s),
                child: ChoiceChip(
                  key: const ValueKey('month-all'),
                  label: const Text('All time'),
                  selected: month == null,
                  onSelected: (_) => _pick(null),
                ),
              ),
              for (final f in everything.months)
                Padding(
                  padding: const EdgeInsets.only(right: Space.s),
                  child: ChoiceChip(
                    key: ValueKey('month-${f.year}-${f.month}'),
                    label: Text(DateFormat('MMM yyyy').format(f.start)),
                    selected: month != null && month.year == f.year && month.month == f.month,
                    onSelected: (_) => _pick(f.start),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: Space.s),
        Text(period, key: const ValueKey('ledger-period'), style: text.labelLarge?.copyWith(color: AppColors.muted)),
        const SizedBox(height: Space.xs),
        LayoutBuilder(builder: (context, box) {
            final perRow = box.maxWidth > 700 ? figures.length : 2;
            final w = (box.maxWidth - Space.s * (perRow - 1)) / perRow;
            return Wrap(
              spacing: Space.s,
              runSpacing: Space.s,
              children: [
                for (final (i, f) in figures.indexed)
                  // One left over on a phone fills its row.
                  SizedBox(width: perRow == 2 && i.isEven && i == figures.length - 1 ? box.maxWidth : w, child: f),
              ],
            );
          }),
        const SizedBox(height: Space.l),

        // Month by month: tap one to see only that month.
        if (everything.months.isNotEmpty) ...[
          Text('Month by month', style: text.titleMedium),
          const SizedBox(height: Space.s),
          Card(
            key: const ValueKey('ledger-months'),
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.xs),
                child: Row(children: [
                  Expanded(flex: 3, child: Text('Month', style: text.labelMedium?.copyWith(color: AppColors.muted))),
                  Expanded(flex: 3, child: Text('Came in', textAlign: TextAlign.right, style: text.labelMedium?.copyWith(color: AppColors.muted))),
                  Expanded(flex: 3, child: Text('Sold', textAlign: TextAlign.right, style: text.labelMedium?.copyWith(color: AppColors.muted))),
                  if (manager)
                    Expanded(flex: 3, child: Text('Business', textAlign: TextAlign.right, style: text.labelMedium?.copyWith(color: AppColors.muted))),
                ]),
              ),
              for (final f in everything.months) ...[
                const Divider(height: 1),
                InkWell(
                  key: ValueKey('month-row-${f.year}-${f.month}'),
                  onTap: () => _pick(f.start),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
                    child: Row(children: [
                      Expanded(flex: 3, child: Text(DateFormat('MMM yyyy').format(f.start), style: text.titleSmall)),
                      Expanded(flex: 3, child: Text(units(f.receivedUnits), textAlign: TextAlign.right, style: text.bodyMedium)),
                      Expanded(flex: 3, child: Text(units(f.soldUnits), textAlign: TextAlign.right, style: text.bodyMedium)),
                      if (manager)
                        Expanded(flex: 3, child: Text(formatRupees(f.soldPaise), textAlign: TextAlign.right, style: text.bodyMedium)),
                    ]),
                  ),
                ),
              ],
            ]),
          ),
          const SizedBox(height: Space.l),
        ],

        Text('Where it came from', style: text.titleMedium),
        const SizedBox(height: Space.s),
        if (ledger.purchases.isEmpty)
          Card(child: Padding(padding: const EdgeInsets.all(Space.l), child: Text(month == null ? 'No stock received for this medicine yet.' : 'Nothing came in during $period.')))
        else
          Card(
            key: const ValueKey('ledger-purchases'),
            child: Column(children: [
              for (final s in ledger.suppliers)
                ListTile(
                  leading: const Icon(PhosphorIconsBold.truck, color: AppColors.muted),
                  title: Text(s.name.isEmpty ? 'Supplier not entered' : s.name, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${s.times} time${s.times == 1 ? '' : 's'} · last ${DateFormat('d MMM yyyy').format(s.lastAt)}'),
                  trailing: Text(units(s.units), style: text.titleSmall),
                ),
              const Divider(height: 1),
              for (var i = 0; i < ledger.purchases.length && (_allReceipts || i < _atFirst); i++) ...[
                if (i > 0) const Divider(height: 1, indent: Space.l, endIndent: Space.l),
                _PurchaseRow(p: ledger.purchases[i], manager: manager, packLabel: m.packSizeLabel),
              ],
              if (ledger.purchases.length > _atFirst && !_allReceipts)
                Padding(
                  padding: const EdgeInsets.all(Space.s),
                  child: TextButton(
                    key: const ValueKey('show-all-purchases'),
                    onPressed: () => setState(() => _allReceipts = true),
                    child: Text('Show all ${ledger.purchases.length} entries'),
                  ),
                ),
            ]),
          ),
        const SizedBox(height: Space.l),

        Text('Bills', style: text.titleMedium),
        const SizedBox(height: Space.s),
        if (ledger.sales.isEmpty)
          Card(child: Padding(padding: const EdgeInsets.all(Space.l), child: Text(month == null ? 'No bill has this medicine yet.' : 'No bill in $period.')))
        else
          Card(
            key: const ValueKey('ledger-bills'),
            child: Column(children: [
              for (var i = 0; i < ledger.sales.length && (_allBills || i < _atFirst); i++) ...[
                if (i > 0) const Divider(height: 1, indent: Space.l, endIndent: Space.l),
                _BillRow(sale: ledger.sales[i], medicineId: m.id, packLabel: m.packSizeLabel),
              ],
              if (ledger.sales.length > _atFirst && !_allBills)
                Padding(
                  padding: const EdgeInsets.all(Space.s),
                  child: TextButton(
                    key: const ValueKey('show-all-bills'),
                    onPressed: () => setState(() => _allBills = true),
                    child: Text('Show all ${ledger.sales.length} bills'),
                  ),
                ),
            ]),
          ),
        const SizedBox(height: Space.xs),
        Text(
          firstBill == null
              ? 'No bills yet.'
              : 'Every bill since ${DateFormat('d MMM yyyy').format(firstBill)} is counted.',
          key: const ValueKey('ledger-range'),
          style: text.bodySmall?.copyWith(color: AppColors.muted),
        ),
      ],
    );
  }
}

/// One bill with this medicine on it: how much of it, for how much.
class _BillRow extends StatelessWidget {
  const _BillRow({required this.sale, required this.medicineId, required this.packLabel});
  final SaleInvoice sale;
  final String medicineId;
  final String packLabel;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final mine = sale.lines.where((l) => l.medicineId == medicineId).toList();
    final units = mine.fold<int>(0, (s, l) => s + l.quantity);
    final paise = mine.fold<int>(0, (s, l) => s + l.lineTotalPaise);
    final perPack = mine.first.unitsPerPack;
    return ListTile(
      dense: true,
      onTap: () => showInvoice(context, sale),
      title: Text('${PackUnits.describeFor(units, perPack, packLabel)} · ${sale.invoiceNumber}'),
      subtitle: Text(DateFormat('d MMM yyyy, hh:mm a').format(sale.createdAt)),
      trailing: Text(formatRupees(paise), style: text.titleSmall),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({super.key, required this.icon, required this.label, required this.value, this.caption});
  final IconData icon;
  final String label;
  final String value;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(Space.m),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 15, color: AppColors.primary),
            const SizedBox(width: Space.xs),
            Expanded(
              child: Text(label,
                  style: text.labelMedium?.copyWith(color: AppColors.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ]),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          ),
          Text(caption ?? '', style: text.bodySmall?.copyWith(color: AppColors.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
        ]),
      ),
    );
  }
}

class _PurchaseRow extends StatelessWidget {
  const _PurchaseRow({required this.p, required this.manager, required this.packLabel});
  final PurchaseRecord p;
  final bool manager;
  final String packLabel;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final perPack = p.unitsPerPack < 1 ? 1 : p.unitsPerPack;
    return ListTile(
      dense: true,
      title: Text(
        '${DateFormat('d MMM yyyy').format(p.createdAt)} · '
        '${p.supplierName.trim().isEmpty ? 'Supplier not entered' : p.supplierName.trim()}',
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          'Batch ${p.batchNumber}',
          if (p.supplierInvoiceNumber.isNotEmpty) 'Bill ${p.supplierInvoiceNumber}',
          if (manager) 'cost ${formatRupees(p.purchasePricePaise)}/pack',
        ].join(' · '),
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(PackUnits.describeFor(p.quantity, perPack, packLabel), style: text.titleSmall),
        if (p.freeQuantity > 0)
          Text('${PackUnits.describeFor(p.freeQuantity, perPack, packLabel)} free', style: text.bodySmall?.copyWith(color: AppColors.accent)),
      ]),
    );
  }
}
