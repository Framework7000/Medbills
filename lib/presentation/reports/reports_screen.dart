import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/models/purchase_record.dart';
import '../../domain/models/sale_invoice.dart';
import '../../domain/models/sale_return.dart';
import '../../domain/models/supplier_account.dart';
import '../../domain/services/billing_calculator.dart';
import '../../domain/services/day_book.dart';
import '../../domain/services/medicine_sales.dart';
import '../../domain/services/pack_units.dart';
import '../../domain/services/stock_summary.dart';
import '../../state/providers.dart';
import '../accounts/supplier_dialogs.dart';
import '../sales/invoice_view.dart';
import '../scenery/top_bar.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import 'sold_medicines_screen.dart';

typedef _Range = Span;

/// The bills and returns of a period together: the figures are only right
/// with both, so neither is shown without the other.
final _periodProvider = Provider.autoDispose
    .family<AsyncValue<({List<SaleInvoice> sales, List<SaleReturn> returns, bool complete})>, _Range>((ref, range) {
  final sales = ref.watch(salesInProvider(range));
  final returns = ref.watch(returnsInProvider(range));
  for (final v in [sales, returns]) {
    if (v.hasError && !v.hasValue) return AsyncValue.error(v.error!, v.stackTrace ?? StackTrace.current);
  }
  if (!sales.hasValue || !returns.hasValue) return const AsyncValue.loading();
  final s = sales.requireValue, r = returns.requireValue;
  return AsyncValue.data((sales: s.items, returns: r.items, complete: s.complete && r.complete));
});

enum _Preset {
  today('Today'),
  yesterday('Yesterday'),
  month('This month'),
  lastMonth('Last month'),
  custom('Custom');

  const _Preset(this.label);
  final String label;
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

_Range _rangeFor(_Preset preset, DateTime now, _Range? custom) {
  final today = _day(now);
  return switch (preset) {
    _Preset.today => (from: today, to: today.add(const Duration(days: 1))),
    _Preset.yesterday => (from: DateTime(today.year, today.month, today.day - 1), to: today),
    _Preset.month => (from: DateTime(today.year, today.month), to: DateTime(today.year, today.month + 1)),
    _Preset.lastMonth => (from: DateTime(today.year, today.month - 1), to: DateTime(today.year, today.month)),
    _Preset.custom => custom ?? (from: today, to: today.add(const Duration(days: 1))),
  };
}

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  _Preset _preset = _Preset.today;
  _Range? _custom;

  /// A month chosen from the month chips (first day), or null.
  DateTime? _month;

  /// The last 12 months before last month, newest first (this month and
  /// last month have their own chips).
  static List<DateTime> _olderMonths(DateTime now) =>
      [for (var i = 2; i <= 13; i++) DateTime(now.year, now.month - i)];

  Future<void> _pickCustom() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: now,
      initialDateRange: _custom == null
          ? DateTimeRange(start: _day(now), end: _day(now))
          : DateTimeRange(start: _custom!.from, end: _custom!.to.subtract(const Duration(days: 1))),
    );
    if (picked == null) return;
    setState(() {
      _custom = (from: _day(picked.start), to: _day(picked.end).add(const Duration(days: 1)));
      _preset = _Preset.custom;
      _month = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider).valueOrNull ?? DateTime.now();
    final month = _month;
    final range = month != null
        ? (from: month, to: DateTime(month.year, month.month + 1))
        : _rangeFor(_preset, now, _custom);
    final period = ref.watch(_periodProvider(range));
    final lastDay = range.to.subtract(const Duration(days: 1));
    final dates = DateFormat('d MMM yyyy');
    // A whole calendar month reads as its name ("November 2026").
    final wholeMonth = range.from.day == 1 &&
        range.to == DateTime(range.from.year, range.from.month + 1) &&
        range.to.difference(range.from).inDays >= 28;
    final rangeLabel = wholeMonth
        ? DateFormat('MMMM yyyy').format(range.from)
        : _day(range.from) == lastDay
            ? dates.format(range.from)
            : '${dates.format(range.from)} – ${dates.format(lastDay)}';

    return Scaffold(
      appBar: TopBar(
        title: const Text('Reports · Profit & Loss'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(PhosphorIconsBold.arrowClockwise),
            onPressed: () => refreshHistory(ref, range),
          ),
        ],
      ),
      body: PageBody(child: Column(children: [
        SizedBox(
          height: 62,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(Space.l, 14, Space.l, Space.s),
            children: [
              for (final p in _Preset.values.where((p) => p != _Preset.custom))
                Padding(
                  padding: const EdgeInsets.only(right: Space.s),
                  child: ChoiceChip(
                    label: Text(p.label),
                    selected: month == null && _preset == p,
                    onSelected: (_) => setState(() {
                      _preset = p;
                      _month = null;
                    }),
                  ),
                ),
              // Older months, one tap each (the last 12 before last month).
              for (final m in _olderMonths(now))
                Padding(
                  padding: const EdgeInsets.only(right: Space.s),
                  child: ChoiceChip(
                    key: ValueKey('month-${m.year}-${m.month}'),
                    label: Text(DateFormat('MMM yyyy').format(m)),
                    selected: month == m,
                    onSelected: (_) => setState(() => _month = m),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(right: Space.s),
                child: ChoiceChip(
                  label: Text(_Preset.custom.label),
                  selected: month == null && _preset == _Preset.custom,
                  onSelected: (_) => _pickCustom(),
                ),
              ),
            ],
          ),
        ),
        const Divider(),
        Expanded(
          child: AsyncBody(
            value: period,
            builder: (p) => _ReportBody(
              sales: p.sales,
              returns: p.returns,
              complete: p.complete,
              range: range,
              rangeLabel: rangeLabel,
            ),
          ),
        ),
      ])),
    );
  }
}

class _ReportBody extends ConsumerWidget {
  const _ReportBody(
      {required this.sales, required this.returns, required this.complete, required this.range, required this.rangeLabel});
  final List<SaleInvoice> sales;
  final List<SaleReturn> returns;
  final bool complete;
  final _Range range;
  final String rangeLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final bills = ref.watch(supplierBillsProvider).valueOrNull ?? const <SupplierBill>[];
    final payments = ref.watch(supplierPaymentsProvider).valueOrNull ?? const <SupplierPayment>[];
    final book = DayBook.build(from: range.from, to: range.to, sales: sales, returns: returns, bills: bills, payments: payments);
    final t = book.total;
    final live = sales.where((s) => !s.isCancelled).toList();
    final roundOff = live.fold<int>(0, (s, i) => s + i.roundOffPaise);
    final owed = ref.watch(supplierLedgerProvider).valueOrNull?.totalOutstandingPaise;
    final items = ref.watch(purchasesInProvider(range)).valueOrNull?.items ?? const <PurchaseRecord>[];

    // GST return figures per slab (taxable value, CGST, SGST).
    final slabs = <double, ({int taxable, int cgst, int sgst})>{};
    for (final sale in live) {
      for (final slab in sale.slabs) {
        final cur = slabs[slab.rate] ?? (taxable: 0, cgst: 0, sgst: 0);
        slabs[slab.rate] = (
          taxable: cur.taxable + slab.taxablePaise,
          cgst: cur.cgst + slab.cgstPaise,
          sgst: cur.sgst + slab.sgstPaise,
        );
      }
    }
    final rates = slabs.keys.toList()..sort();

    // Schedule H1 / X register: every restricted line sold in the period.
    final register = [
      for (final sale in live)
        for (final line in sale.lines)
          if (line.scheduleType.requiresRegisterEntry) (sale: sale, line: line),
    ];

    // Every medicine sold in the period (returns taken off); the card shows
    // the top ten by amount and "See all" opens the whole list.
    final sold = MedicineSales.build(live, returns: returns);
    final top = MedicineSales.byAmount(sold);

    final stock = ref.watch(stockIndexProvider).valueOrNull?.values.toList() ?? const <StockSummary>[];
    final labels = {for (final s in stock) s.medicine.id: s.medicine.packSizeLabel};
    final low = stock.where((s) => s.isLowStock).length;
    final out = stock.where((s) => s.isOutOfStock).length;
    final expiring = stock.where((s) => s.hasExpiringSoon).length;
    final expired = stock.where((s) => s.hasExpiredStock).length;

    final days = book.byDay.keys.toList()..sort();
    final perDay = [for (final d in days) book.byDay[d]!];
    final dayFormat = days.length > 31 ? DateFormat('d MMM') : DateFormat('d');

    final cards = <Widget>[
      _Section(
        title: 'Sales by payment · $rangeLabel',
        icon: PhosphorIconsBold.chartPieSlice,
        children: [
          DonutChart(
            centerLabel: 'net sales',
            slices: [
              ChartSlice('Cash', t.cashSalesPaise, ChartColors.cash),
              ChartSlice('UPI', t.upiSalesPaise, ChartColors.upi),
              if (t.cardSalesPaise != 0) ChartSlice('Card', t.cardSalesPaise, ChartColors.card),
              if (t.udhaarSalesPaise != 0) ChartSlice('Udhaar', t.udhaarSalesPaise, ChartColors.udhaar),
            ],
          ),
        ],
      ),
      _Section(
        title: 'Money in and out',
        icon: PhosphorIconsBold.arrowsDownUp,
        children: [
          DonutChart(
            centerLabel: t.netCashPaise >= 0 ? 'plus' : 'minus',
            centerValue: '${t.netCashPaise >= 0 ? '+' : '−'}${formatRupees(t.netCashPaise.abs())}',
            centerColor: t.netCashPaise >= 0 ? AppColors.accent : AppColors.danger,
            slices: [
              ChartSlice('Came in', t.cashInPaise, ChartColors.cash),
              ChartSlice('Paid out', t.paidOutPaise, ChartColors.out),
            ],
          ),
          const SizedBox(height: Space.s),
          AmountRow('Plus / minus', '${t.netCashPaise >= 0 ? '+' : '−'}${formatRupees(t.netCashPaise.abs())}', emphasis: true),
        ],
      ),
      if (days.length > 1)
        _Section(
          title: 'Day by day',
          icon: PhosphorIconsBold.chartBar,
          children: [
            GroupedBarChart(
              labels: [for (final d in days) dayFormat.format(d)],
              series: [
                BarSeries('Sales', ChartColors.cash, [for (final f in perDay) f.netSalesPaise]),
                BarSeries('Profit', ChartColors.upi, [for (final f in perDay) f.grossProfitPaise.clamp(0, 1 << 40)]),
                BarSeries('Paid out', ChartColors.out, [for (final f in perDay) f.paidOutPaise]),
              ],
            ),
          ],
        ),
      // Table 1 — Sales.
      _Section(
        title: '1 · Sales',
        icon: PhosphorIconsBold.receipt,
        children: [
          AmountRow('Bills', '${t.bills}${t.cancelledBills > 0 ? ' (+${t.cancelledBills} cancelled)' : ''}'),
          AmountRow('Sales (after discount)', formatRupees(t.salesPaise)),
          if (t.discountPaise > 0) AmountRow('Discount given', formatRupees(t.discountPaise)),
          if (t.refundPaise > 0) AmountRow('Returns (${t.returnsCount})', '−${formatRupees(t.refundPaise)}'),
          AmountRow('Net sales', formatRupees(t.netSalesPaise), emphasis: true),
          AmountRow('Cash', formatRupees(t.cashSalesPaise)),
          AmountRow('UPI', formatRupees(t.upiSalesPaise)),
          if (t.cardSalesPaise != 0) AmountRow('Card', formatRupees(t.cardSalesPaise)),
          if (t.udhaarSalesPaise != 0) AmountRow('Udhaar (credit)', formatRupees(t.udhaarSalesPaise)),
          AmountRow('Round-off', formatRupees(roundOff)),
          AmountRow('GST included', formatRupees(t.netGstPaise)),
          const Divider(height: Space.l),
          AmountRow('Cost of goods sold', formatRupees(t.netCostPaise)),
          AmountRow(
            'Gross profit',
            '${formatRupees(t.grossProfitPaise)} (${t.marginPercent.toStringAsFixed(1)}%)',
            emphasis: true,
          ),
          Text('Net sales minus the purchase rate of what was sold (returns taken out).',
              style: text.bodySmall?.copyWith(color: AppColors.muted)),
        ],
      ),
      // Table 2 — Purchase & Payment.
      _Section(
        title: '2 · Purchase & Payment',
        icon: PhosphorIconsBold.truck,
        children: [
          AmountRow('Purchases in cash', formatRupees(t.cashPurchasePaise)),
          AmountRow('Purchases on udhaar', formatRupees(t.creditPurchasePaise)),
          AmountRow('Total purchases', formatRupees(t.purchasePaise), emphasis: true),
          AmountRow('Payments of old bills', formatRupees(t.paymentsPaise)),
          AmountRow('Total paid out', formatRupees(t.paidOutPaise), emphasis: true),
          if (book.purchases.isNotEmpty) ...[
            const Divider(height: Space.l),
            Text('Purchases', style: text.titleSmall),
            for (final b in book.purchases)
              _RowLink(
                onTap: () => showSupplierBillDialog(context, bill: b),
                title: '${b.distributorName} · ${b.billNumber.isEmpty ? 'no bill no.' : 'bill ${b.billNumber}'}',
                subtitle: '${DateFormat('d MMM').format(b.billDate)} · ${b.isCredit ? 'Udhaar' : 'Cash'}',
                amount: b.totalPaise,
              ),
          ],
          if (items.isNotEmpty) ...[
            const Divider(height: Space.l),
            Text('What was bought', style: text.titleSmall),
            for (final p in items.take(60))
              _RowLink(
                title: '${p.medicineName} · ${PackUnits.describeFor(p.quantity, p.unitsPerPack, labels[p.medicineId] ?? '')}',
                subtitle: '${p.supplierName.isEmpty ? 'No supplier' : p.supplierName}'
                    '${p.supplierInvoiceNumber.isEmpty ? '' : ' · bill ${p.supplierInvoiceNumber}'} · '
                    '${DateFormat('d MMM').format(p.createdAt)}',
                amount: p.totalCostPaise,
              ),
            if (items.length > 60)
              Text('+ ${items.length - 60} more in Purchases', style: text.bodySmall?.copyWith(color: AppColors.muted)),
          ],
          if (book.payments.isNotEmpty) ...[
            const Divider(height: Space.l),
            Text('Payments', style: text.titleSmall),
            for (final p in book.payments)
              _RowLink(
                onTap: () => showSupplierPaymentDialog(context, payment: p),
                title: '${p.distributorName}${p.billNumber.isEmpty ? '' : ' · bill ${p.billNumber}'}',
                subtitle: '${DateFormat('d MMM').format(p.paidOn)} · ${p.via.label}',
                amount: p.amountPaise,
              ),
          ],
        ],
      ),
      // Table 3 — Totals.
      _Section(
        title: '3 · Total',
        icon: PhosphorIconsBold.calculator,
        children: [
          AmountRow('Total sales (net)', formatRupees(t.netSalesPaise)),
          AmountRow('Money came in (cash + UPI + card)', formatRupees(t.cashInPaise)),
          AmountRow('Total paid (purchases + payments)', formatRupees(t.paidOutPaise)),
          AmountRow('Plus / minus', '${t.netCashPaise >= 0 ? '+' : '−'}${formatRupees(t.netCashPaise.abs())}', emphasis: true),
          const Divider(height: Space.l),
          AmountRow('Gross profit on sales', formatRupees(t.grossProfitPaise), emphasis: true),
          if (t.udhaarSalesPaise != 0) AmountRow('Udhaar given to customers', formatRupees(t.udhaarSalesPaise)),
          if (owed != null) AmountRow('Udhaar owed to distributors (now)', formatRupees(owed)),
        ],
      ),
      _Section(
        title: 'GST summary (intra-state)',
        icon: PhosphorIconsBold.percent,
        children: [
          if (rates.isEmpty) const Text('No taxable sales.'),
          for (final r in rates) ...[
            Text('GST ${percentText(r)}', style: text.titleSmall),
            AmountRow('Taxable value', formatRupees(slabs[r]!.taxable)),
            AmountRow('CGST ${percentText(r / 2)}', formatRupees(slabs[r]!.cgst)),
            AmountRow('SGST ${percentText(r / 2)}', formatRupees(slabs[r]!.sgst)),
            const SizedBox(height: Space.s),
          ],
        ],
      ),
      _Section(
        title: 'Stock alerts (now)',
        icon: PhosphorIconsBold.warning,
        children: [
          AmountRow('Low stock', '$low'),
          AmountRow('Out of stock', '$out'),
          AmountRow('Expiring in 90 days', '$expiring'),
          AmountRow('Holding expired stock', '$expired'),
        ],
      ),
      _Section(
        title: 'Top medicines',
        icon: PhosphorIconsBold.trophy,
        children: [
          if (top.isEmpty) const Text('No sales.'),
          for (final t in top.take(10))
            AmountRow('${t.name} · ${PackUnits.describeFor(t.units, t.perPack, labels[t.medicineId] ?? '')}', formatRupees(t.valuePaise)),
          if (top.length > 10)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('see-all-medicines'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => SoldMedicinesScreen(rows: sold, periodLabel: rangeLabel, labels: labels),
                )),
                child: Text('See all ${top.length} medicines'),
              ),
            ),
        ],
      ),
      _Section(
        title: 'Schedule H1 / X register',
        icon: PhosphorIconsBold.shieldCheck,
        children: [
          if (register.isEmpty) const Text('No restricted medicines sold in this period.'),
          for (final e in register)
            InkWell(
              onTap: () => showInvoice(context, e.sale),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.xs),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${e.line.name} · ${PackUnits.describeFor(e.line.quantity, e.line.unitsPerPack, labels[e.line.medicineId] ?? '')} · batch ${e.line.batchNumber}',
                      style: text.bodyMedium),
                  Text(
                    '${DateFormat('d MMM, hh:mm a').format(e.sale.createdAt)} · ${e.sale.invoiceNumber}\n'
                    'Patient ${e.sale.prescription?.patientName ?? '—'} (${e.sale.prescription?.patientPhone ?? '—'}) · '
                    'Dr ${e.sale.prescription?.doctorName ?? '—'}, Reg. ${e.sale.prescription?.doctorRegistrationNumber ?? '—'}',
                    style: text.bodySmall?.copyWith(color: AppColors.muted),
                  ),
                ]),
              ),
            ),
        ],
      ),
    ];

    return LayoutBuilder(builder: (context, c) {
      final columns = c.maxWidth >= 1100 ? 3 : (c.maxWidth >= 720 ? 2 : 1);
      return SingleChildScrollView(
        padding: const EdgeInsets.all(Space.l),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(rangeLabel, style: text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            OutlinedButton.icon(
              key: const ValueKey('share-summary'),
              onPressed: () => launchUrl(
                Uri.parse('https://wa.me/?text=${Uri.encodeComponent(t.summaryText(
                  shop: ref.read(storeProvider).valueOrNull?.name ?? 'Shop',
                  period: rangeLabel,
                ))}'),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(PhosphorIconsBold.whatsappLogo),
              label: const Text('Share summary'),
            ),
          ]),
          if (!complete) ...[
            const SizedBox(height: Space.xs),
            OfflineNote(onRetry: () => refreshHistory(ref, range)),
          ],
          const SizedBox(height: Space.m),
          StatGrid(children: [
            StatTile(label: 'Net sales', icon: PhosphorIconsBold.receipt, paise: t.netSalesPaise, caption: '${t.bills} bill${t.bills == 1 ? '' : 's'}'),
            StatTile(
              label: 'Gross profit',
              icon: PhosphorIconsBold.trendUp,
              paise: t.grossProfitPaise,
              color: AppColors.accent,
              caption: '${t.marginPercent.toStringAsFixed(1)}% margin',
            ),
            StatTile(
                label: 'Paid out',
                icon: PhosphorIconsBold.arrowUpRight,
                paise: t.paidOutPaise,
                color: AppColors.warning,
                caption: 'Cash buys + payments'),
            StatTile(
                label: 'Plus / minus',
                icon: PhosphorIconsBold.scales,
                paise: t.netCashPaise,
                signed: true,
                caption: 'Came in − paid out'),
          ]),
          const SizedBox(height: Space.l),
          // Each column keeps its own flow, so a short card leaves no hole
          // beside a tall one.
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var col = 0; col < columns; col++) ...[
              if (col > 0) const SizedBox(width: Space.l),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var i = col; i < cards.length; i += columns) ...[
                    if (i >= columns) const SizedBox(height: Space.l),
                    cards[i],
                  ],
                ]),
              ),
            ],
          ]),
        ]),
      );
    });
  }
}

class _RowLink extends StatelessWidget {
  const _RowLink({required this.title, required this.subtitle, required this.amount, this.onTap});
  final String title;
  final String subtitle;
  final int amount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.xs),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: text.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
              Text(subtitle, style: text.bodySmall?.copyWith(color: AppColors.muted)),
            ]),
          ),
          const SizedBox(width: Space.s),
          Text(formatRupees(amount), style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.icon = PhosphorIconsBold.chartBar});
  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.l),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SectionHeader(title, icon: icon),
          ...children,
        ]),
      ),
    );
  }
}
