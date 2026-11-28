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
import '../theme.dart';
import '../widgets/common.dart';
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

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(stockIndexProvider);
    return Scaffold(
      appBar: AppBar(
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
      body: AsyncBody<Map<String, StockSummary>>(
        value: index,
        builder: (index) {
          final q = _query.text.trim().toLowerCase();
          final all = index.values.toList();
          final shown =
              all
                  .where(_filter.matches)
                  .where(
                    (s) =>
                        q.isEmpty ||
                        s.medicine.name.toLowerCase().contains(q) ||
                        s.medicine.genericName.toLowerCase().contains(q) ||
                        s.medicine.manufacturer.toLowerCase().contains(q) ||
                        s.medicine.shelfLocation.toLowerCase() == q,
                  )
                  .toList()
                ..sort((a, b) => a.medicine.name.toLowerCase().compareTo(b.medicine.name.toLowerCase()));
          int count(_Filter f) => all.where(f.matches).length;

          final manager = ref.watch(currentUserProvider)?.role.canManageStock ?? false;
          return Column(
            children: [
              if (manager) _StockValueBar(value: InventoryValue.of(all)),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, 0),
                child: TextField(
                  controller: _query,
                  decoration: const InputDecoration(
                    hintText: 'Search name, generic, manufacturer or shelf',
                    prefixIcon: Icon(PhosphorIconsBold.magnifyingGlass),
                  ),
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
                    : ListView.separated(
                        itemCount: shown.length,
                        separatorBuilder: (_, _) => const Divider(indent: Space.l, endIndent: Space.l),
                        itemBuilder: (context, i) => FadeSlideIn(index: i, child: _StockTile(stock: shown[i])),
                      ),
              ),
            ],
          );
        },
      ),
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
          colors: [AppColors.primary, Color.lerp(AppColors.primary, AppColors.accent, 0.7)!],
        ),
        boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.14), blurRadius: 24, offset: const Offset(0, 4))],
      ),
      child: Row(
        children: [
          const Icon(PhosphorIconsBold.coins, color: Colors.white, size: 28),
          const SizedBox(width: Space.l),
          tile('Stock value (cost)', value.costPaise),
          tile('At MRP', value.mrpPaise),
          if (value.expiredCostPaise > 0)
            tile('Expired', value.expiredCostPaise, color: const Color(0xFFFFC9C4)),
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
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MedicineDetailScreen(medicineId: m.id))),
      leading: MedicineIcon(name: m.name, packLabel: m.packSizeLabel),
      title: Row(
        children: [
          Flexible(child: Text(m.name, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: Space.s),
          ScheduleBadge(m.scheduleType),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${m.manufacturer} · ${m.packSizeLabel}${m.shelfLocation.isEmpty ? '' : ' · ${m.shelfLocation}'}',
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
              PackUnits.describe(stock.sellableUnits, m.unitsPerPack),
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
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final m = stock.medicine;
    String rate(double r) => r.toStringAsFixed(0);

    return Scaffold(
      appBar: AppBar(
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
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(Space.l),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(Space.l),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: Space.s,
                      runSpacing: Space.xs,
                      children: [ScheduleBadge(m.scheduleType), StockFlags(stock)],
                    ),
                    const SizedBox(height: Space.s),
                    Text(m.genericName, style: text.bodyLarge),
                    Text('${m.manufacturer} · ${m.type}', style: text.bodyMedium?.copyWith(color: AppColors.muted)),
                    const Divider(height: Space.xl),
                    AmountRow('Pack', '${m.packSizeLabel} (${m.unitsPerPack} unit${m.unitsPerPack == 1 ? '' : 's'})'),
                    AmountRow('Schedule', m.scheduleType.label),
                    AmountRow('GST / HSN', '${rate(m.gstRate)}% / ${m.hsnCode}'),
                    AmountRow('Sellable stock', PackUnits.describe(stock.sellableUnits, m.unitsPerPack)),
                    AmountRow('Reorder below', PackUnits.describe(m.minStock, m.unitsPerPack)),
                    if (m.shelfLocation.isNotEmpty) AmountRow('Shelf', m.shelfLocation),
                    if ((m.barcode ?? '').isNotEmpty) AmountRow('Barcode', m.barcode!),
                  ],
                ),
              ),
            ),
            const SizedBox(height: Space.l),
            _Ledger(stock: stock, manager: manager),
            const SizedBox(height: Space.l),
            Text('Batches (nearest expiry first)', style: text.titleMedium),
            const SizedBox(height: Space.s),
            if (stock.batches.isEmpty)
              const Card(
                child: Padding(padding: EdgeInsets.all(Space.l), child: Text('No batches received yet.')),
              ),
            for (final b in stock.batches) ...[
              _BatchCard(batch: b, unitsPerPack: m.unitsPerPack, asOf: stock.asOf, manager: manager),
              const SizedBox(height: Space.s),
            ],
            const SizedBox(height: Space.l),
            _RecentSales(medicineId: medicineId, manager: manager),
          ],
        ),
      ),
    );
  }
}

/// This medicine's own sale history and, for managers, the profit it has
/// actually made — not just the store-wide figure in Reports.
class _RecentSales extends ConsumerStatefulWidget {
  const _RecentSales({required this.medicineId, required this.manager});
  final String medicineId;
  final bool manager;

  @override
  ConsumerState<_RecentSales> createState() => _RecentSalesState();
}

class _RecentSalesState extends ConsumerState<_RecentSales> {
  bool _all = false;
  String get medicineId => widget.medicineId;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sales = ref.watch(recentSalesProvider).valueOrNull ?? const <SaleInvoice>[];
    final rows = <(SaleInvoice, SaleLine)>[
      for (final s in sales)
        if (!s.isCancelled)
          for (final l in s.lines)
            if (l.medicineId == medicineId) (s, l),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Totals (net of returns) are in the stock story above; this is the
        // list of bills.
        Text('Bills', style: text.titleMedium),
        const SizedBox(height: Space.s),
        if (rows.isEmpty)
          const Card(
            child: Padding(padding: EdgeInsets.all(Space.l), child: Text('No sales of this medicine yet.')),
          )
        else
          Card(
            child: Column(
              children: [
                for (var i = 0; i < rows.length && (_all || i < 20); i++) ...[
                  if (i > 0) const Divider(height: 1, indent: Space.l, endIndent: Space.l),
                  ListTile(
                    onTap: () => showInvoice(context, rows[i].$1),
                    title: Text(
                      '${PackUnits.describe(rows[i].$2.quantity, rows[i].$2.unitsPerPack)} · ${rows[i].$1.invoiceNumber}',
                    ),
                    subtitle: Text(DateFormat('d MMM yyyy, hh:mm a').format(rows[i].$1.createdAt)),
                    trailing: Text(formatRupees(rows[i].$2.lineTotalPaise), style: text.titleSmall),
                  ),
                ],
                if (rows.length > 20 && !_all)
                  Padding(
                    padding: const EdgeInsets.all(Space.s),
                    child: TextButton(
                      key: const ValueKey('show-all-bills'),
                      onPressed: () => setState(() => _all = true),
                      child: Text('Show all ${rows.length} bills'),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _BatchCard extends ConsumerWidget {
  const _BatchCard({required this.batch, required this.unitsPerPack, required this.asOf, required this.manager});
  final Batch batch;
  final int unitsPerPack;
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
                            '$days days left',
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
                          label: Text(PackUnits.describe(batch.quantity, unitsPerPack), style: text.titleSmall),
                          onPressed: () => showStockAdjustDialog(context, batch, unitsPerPack),
                        ),
                      )
                    else
                      Text(PackUnits.describe(batch.quantity, unitsPerPack), style: text.bodyMedium),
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

/// The medicine's whole story at a glance: how much came in and from whom,
/// how much went out on how many bills (and for how much), what came back,
/// what is left — then every stock receipt, newest first.
class _Ledger extends ConsumerStatefulWidget {
  const _Ledger({required this.stock, required this.manager});
  final StockSummary stock;
  final bool manager;

  @override
  ConsumerState<_Ledger> createState() => _LedgerState();
}

class _LedgerState extends ConsumerState<_Ledger> {
  bool _allPurchases = false;
  StockSummary get stock => widget.stock;
  bool get manager => widget.manager;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final m = stock.medicine;
    final sales = ref.watch(recentSalesProvider).valueOrNull ?? const <SaleInvoice>[];
    final ledger = MedicineLedger.build(
      medicineId: m.id,
      purchases: ref.watch(purchasesProvider).valueOrNull ?? const <PurchaseRecord>[],
      sales: sales,
    );
    final oldest = sales.isEmpty ? null : sales.map((s) => s.createdAt).reduce((a, b) => a.isBefore(b) ? a : b);
    String units(int u) => u == 0 ? '0' : PackUnits.describe(u, m.unitsPerPack);
    final figures = [
      _Figure(key: const ValueKey('ledger-in'), icon: PhosphorIconsBold.truck, label: 'Came in', value: units(ledger.receivedUnits),
          caption: ledger.freeUnits > 0 ? 'incl. ${units(ledger.freeUnits)} free' : null),
      _Figure(key: const ValueKey('ledger-sold'), icon: PhosphorIconsBold.receipt, label: 'Sold', value: units(ledger.soldUnits),
          caption: '${ledger.billCount} bill${ledger.billCount == 1 ? '' : 's'}'),
      if (manager)
        _Figure(key: const ValueKey('ledger-amount'), icon: PhosphorIconsBold.currencyInr, label: 'Bills amount', value: formatRupees(ledger.soldPaise),
            caption: 'profit ${formatRupees(ledger.profitPaise)}'),
      _Figure(key: const ValueKey('ledger-returned'), icon: PhosphorIconsBold.arrowUUpLeft, label: 'Returned', value: units(ledger.returnedUnits)),
      _Figure(key: const ValueKey('ledger-left'), icon: PhosphorIconsBold.package, label: 'Left', value: units(stock.sellableUnits),
          caption: '${stock.batches.where((b) => b.quantity > 0).length} of ${ledger.batchesReceived > stock.batches.length ? ledger.batchesReceived : stock.batches.length} batches'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Stock story', style: text.titleMedium),
        const SizedBox(height: Space.s),
        LayoutBuilder(builder: (context, box) {
          final perRow = box.maxWidth > 700 ? figures.length : 2;
          final w = (box.maxWidth - Space.s * (perRow - 1)) / perRow;
          return Wrap(
            spacing: Space.s,
            runSpacing: Space.s,
            children: [for (final f in figures) SizedBox(width: w, child: f)],
          );
        }),
        const SizedBox(height: Space.l),
        Text('Where it came from', style: text.titleMedium),
        const SizedBox(height: Space.s),
        if (ledger.purchases.isEmpty)
          const Card(
            child: Padding(padding: EdgeInsets.all(Space.l), child: Text('No stock received for this medicine yet.')),
          )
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
              for (var i = 0; i < ledger.purchases.length && (_allPurchases || i < 30); i++) ...[
                if (i > 0) const Divider(height: 1, indent: Space.l, endIndent: Space.l),
                _PurchaseRow(p: ledger.purchases[i], manager: manager),
              ],
              if (ledger.purchases.length > 30 && !_allPurchases)
                Padding(
                  padding: const EdgeInsets.all(Space.s),
                  child: TextButton(
                    key: const ValueKey('show-all-purchases'),
                    onPressed: () => setState(() => _allPurchases = true),
                    child: Text('Show all ${ledger.purchases.length} entries'),
                  ),
                ),
            ]),
          ),
        const SizedBox(height: Space.xs),
        Text(
            oldest == null
                ? 'No bills yet.'
                : 'Sales counted from ${DateFormat('d MMM yyyy').format(oldest)} '
                    '(${sales.length >= 300 ? 'the latest 300 bills' : 'all ${sales.length} bills'}).',
            key: const ValueKey('ledger-range'),
            style: text.bodySmall?.copyWith(color: AppColors.muted)),
      ],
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
  const _PurchaseRow({required this.p, required this.manager});
  final PurchaseRecord p;
  final bool manager;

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
        Text(PackUnits.describe(p.quantity, perPack), style: text.titleSmall),
        if (p.freeQuantity > 0)
          Text('${PackUnits.describe(p.freeQuantity, perPack)} free', style: text.bodySmall?.copyWith(color: AppColors.accent)),
      ]),
    );
  }
}
