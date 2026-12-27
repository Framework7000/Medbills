import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../domain/models/sale_invoice.dart';
import '../../domain/services/bill_search.dart';
import '../../domain/services/billing_calculator.dart';
import '../../state/providers.dart';
import '../scenery/top_bar.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import 'invoice_view.dart';

enum _Show { all, cancelled, credit }

class BillHistoryScreen extends ConsumerStatefulWidget {
  const BillHistoryScreen({super.key});

  @override
  ConsumerState<BillHistoryScreen> createState() => _BillHistoryScreenState();
}

class _BillHistoryScreenState extends ConsumerState<BillHistoryScreen> {
  final _query = TextEditingController();
  DateTime? _day; // null = most recent bills
  _Show _show = _Show.all;

  /// Searching every bill ever, not only the latest ones.
  bool _older = false;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final picked = await pickDay(context, current: _day, first: DateTime(2020), helpText: 'Show bills of');
    if (picked != null) setState(() => _day = DateTime(picked.year, picked.month, picked.day));
  }

  bool _matches(SaleInvoice s, String q) {
    // An edited bill's old copy stays on record but isn't listed: the
    // corrected bill (same number) is.
    if (s.isReplaced) return false;
    if (_show == _Show.cancelled && !s.isCancelled) return false;
    if (_show == _Show.credit && s.paymentMode != PaymentMode.credit) return false;
    return billMatches(s, q);
  }

  @override
  Widget build(BuildContext context) {
    final day = _day;
    final recent = ref.watch(recentSalesProvider);
    final span = day != null
        ? (from: day, to: DateTime(day.year, day.month, day.day + 1))
        : (_older ? ref.watch(allTimeProvider) : null);
    final sales = span == null ? recent : ref.watch(salesInProvider(span)).whenData((p) => p.items);
    final canSearchOlder = day == null &&
        !_older &&
        _query.text.trim().isNotEmpty &&
        (recent.valueOrNull?.length ?? 0) >= liveBills;
    final olderButton = SearchOlderButton(onPressed: () => setState(() => _older = true));
    final udhaar = (ref.watch(storeProvider).valueOrNull?.udhaarEnabled ?? false) ||
        (sales.valueOrNull?.any((s) => s.paymentMode == PaymentMode.credit) ?? false);
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: const TopBar(title: Text('Bills')),
      body: PageBody(child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, 0),
          child: SearchBox(
            controller: _query,
            hint: 'Bill no., name, mobile or medicine',
            onChanged: (v) => setState(() {
              if (v.trim().isEmpty) _older = false;
            }),
          ),
        ),
        SizedBox(
          height: 56,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
            children: [
              InputChip(
                avatar: const Icon(PhosphorIconsBold.calendar, size: 16),
                label: Text(day == null ? 'Latest bills' : DateFormat('d MMM yyyy').format(day)),
                onPressed: _pickDay,
                onDeleted: day == null ? null : () => setState(() => _day = null),
              ),
              const SizedBox(width: Space.s),
              for (final (value, label) in [
                (_Show.all, 'All'),
                // Only where the shop sells on udhaar (or has).
                if (_show == _Show.credit || udhaar) (_Show.credit, 'Udhaar'),
                (_Show.cancelled, 'Cancelled'),
              ]) ...[
                ChoiceChip(
                  label: Text(label),
                  selected: _show == value,
                  onSelected: (_) => setState(() => _show = value),
                ),
                const SizedBox(width: Space.s),
              ],
            ],
          ),
        ),
        const Divider(),
        Expanded(
          child: AsyncBody<List<SaleInvoice>>(
            value: sales,
            builder: (list) {
              final q = _query.text.trim().toLowerCase();
              final shown = list.where((s) => _matches(s, q)).toList();
              final live = shown.where((s) => !s.isCancelled);
              final total = live.fold<int>(0, (sum, s) => sum + s.payablePaise);
              if (shown.isEmpty) {
                return EmptyState(
                  icon: PhosphorIconsBold.receipt,
                  title: list.isEmpty ? (day == null ? 'No bills yet' : 'No bills on this day') : 'Nothing matches',
                  message: list.isEmpty && day == null ? 'Completed sales from every counter appear here.' : null,
                  action: canSearchOlder ? olderButton : null,
                );
              }
              return Column(children: [
                // Of a search, a filter or one day; the latest bills have
                // their figures over each day.
                if (day != null || q.isNotEmpty || _show != _Show.all)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s),
                    child: Row(children: [
                      Expanded(
                        child: Text('${shown.length} bill${shown.length == 1 ? '' : 's'}',
                            style: text.bodyMedium?.copyWith(color: AppColors.muted)),
                      ),
                      Text('Total ${formatRupees(total)}', style: text.titleSmall),
                    ]),
                  ),
                Expanded(
                  child: _byDay(
                      shown,
                      // Another day or filter starts at its top.
                      key: ValueKey((_show, day)),
                      // One chosen day needs no heading of its own.
                      headings: day == null,
                      // The latest bills can start in the middle of a day.
                      lastDayComplete: span != null || list.length < liveBills,
                      end: canSearchOlder ? olderButton : null,
                    ),
                ),
              ]);
            },
          ),
        ),
      ])),
    );
  }
}

/// [bills] (newest first) with a heading over each day: how many, how much.
Widget _byDay(List<SaleInvoice> bills, {Key? key, required bool headings, required bool lastDayComplete, Widget? end}) {
  // Who billed it, only where more than one person does.
  final people = {for (final s in bills) s.createdByName}.length > 1;
  final rows = <Object>[]; // a day's bills (its heading), or one bill
  for (var i = 0; i < bills.length;) {
    final d = bills[i].createdAt;
    final day = bills
        .skip(i)
        .takeWhile((s) => s.createdAt.year == d.year && s.createdAt.month == d.month && s.createdAt.day == d.day)
        .toList();
    if (headings) rows.add(day);
    rows.addAll(day);
    i += day.length;
  }
  return Arrivals(
    on: key,
    child: ListView.builder(
      key: key,
      itemCount: rows.length + (end == null ? 0 : 1),
      itemBuilder: (context, i) {
        if (i == rows.length) return end!;
        final row = rows[i];
        return Arrive(
          turn: i,
          child: row is List<SaleInvoice>
              ? _DayHeading(bills: row, complete: lastDayComplete || !identical(row.last, bills.last))
              : Column(children: [
                  _SaleTile(sale: row as SaleInvoice, withDate: !headings, withPerson: people),
                  if (i + 1 < rows.length && rows[i + 1] is SaleInvoice) const Divider(indent: Space.l, endIndent: Space.l),
                ]),
        );
      },
    ),
  );
}

class _DayHeading extends StatelessWidget {
  const _DayHeading({required this.bills, required this.complete});
  final List<SaleInvoice> bills;

  /// Whether these are all of the day's bills: only then is there a total.
  final bool complete;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelMedium?.copyWith(color: AppColors.muted);
    final day = bills.first.createdAt;
    final now = DateTime.now();
    final ago = DateTime(now.year, now.month, now.day).difference(DateTime(day.year, day.month, day.day)).inDays;
    final live = bills.where((s) => !s.isCancelled);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.xs),
      child: Row(children: [
        Expanded(
          child: Text(
            switch (ago) {
              0 => 'Today',
              1 => 'Yesterday',
              _ => DateFormat(day.year == now.year ? 'EEE, d MMM' : 'EEE, d MMM yyyy').format(day),
            },
            style: style?.copyWith(color: AppColors.primary, fontWeight: FontWeight.w600),
          ),
        ),
        if (complete)
          Text(
              '${bills.length} bill${bills.length == 1 ? '' : 's'} · '
              '${formatRupees(live.fold(0, (sum, s) => sum + s.payablePaise))}',
              style: style),
      ]),
    );
  }
}

class _SaleTile extends StatelessWidget {
  const _SaleTile({required this.sale, required this.withDate, required this.withPerson});
  final SaleInvoice sale;
  final bool withDate;
  final bool withPerson;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final patient = sale.prescription?.patientName ?? '';
    final who = sale.shortCustomerName == 'Walk-in' && patient.isNotEmpty ? patient : sale.shortCustomerName;
    return ListTile(
      onTap: () => showInvoice(context, sale),
      title: Row(children: [
        Flexible(child: Text(sale.invoiceNumber, overflow: TextOverflow.ellipsis)),
        const SizedBox(width: Space.s),
        if (sale.isCancelled)
          const Pill('Cancelled', foreground: AppColors.danger, background: AppColors.dangerContainer)
        else if (sale.paymentMode == PaymentMode.credit)
          const Pill('Udhaar', foreground: AppColors.warning, background: AppColors.warningContainer),
        if (sale.hasReturns) ...[
          const SizedBox(width: Space.xs),
          const Pill('Return', foreground: AppColors.warning, background: AppColors.warningContainer),
        ],
        if (sale.discountPaise > 0) ...[
          const SizedBox(width: Space.xs),
          Pill('Discount', foreground: AppColors.accent, background: AppColors.primaryContainer),
        ],
      ]),
      subtitle: Text(
        facts([
          DateFormat(withDate ? 'd MMM, hh:mm a' : 'hh:mm a').format(sale.createdAt),
          who,
          if (withPerson) sale.createdByName,
          // Where there is room, what was sold; on a phone how many.
          if (context.isWide)
            sale.lines.map((l) => l.name).toSet().join(', ')
          else
            '${sale.itemCount} item${sale.itemCount == 1 ? '' : 's'}',
        ]),
        maxLines: context.isWide ? 1 : 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 120),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(
            formatRupees(sale.payablePaise),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.titleSmall?.copyWith(
              decoration: sale.isCancelled ? TextDecoration.lineThrough : null,
              color: sale.isCancelled ? AppColors.muted : null,
            ),
          ),
          Text(sale.isEdited ? '${sale.paymentLabel} · edited' : sale.paymentLabel, style: text.bodySmall?.copyWith(color: AppColors.muted)),
        ]),
      ),
    );
  }
}
