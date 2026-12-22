import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../domain/models/sale_invoice.dart';
import '../../domain/services/bill_search.dart';
import '../../domain/services/billing_calculator.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';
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
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _day ?? now,
      firstDate: DateTime(2020),
      lastDate: now,
      helpText: 'Show bills of',
    );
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
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Bills')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, 0),
          child: TextField(
            controller: _query,
            decoration: InputDecoration(
              hintText: 'Invoice no., customer, mobile or medicine',
              prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass),
              suffixIcon: _query.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(PhosphorIconsBold.x),
                      onPressed: () => setState(() {
                        _query.clear();
                        _older = false;
                      }),
                    ),
            ),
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
              for (final (value, label) in const [
                (_Show.all, 'All'),
                (_Show.credit, 'Udhaar'),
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
                  child: ListView.separated(
                    itemCount: shown.length + (canSearchOlder ? 1 : 0),
                    separatorBuilder: (_, _) => const Divider(indent: Space.l, endIndent: Space.l),
                    itemBuilder: (context, i) =>
                        i == shown.length ? olderButton : FadeSlideIn(index: i, child: _SaleTile(sale: shown[i])),
                  ),
                ),
              ]);
            },
          ),
        ),
      ]),
    );
  }
}

class _SaleTile extends StatelessWidget {
  const _SaleTile({required this.sale});
  final SaleInvoice sale;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final who = sale.customerName.isNotEmpty
        ? sale.customerName
        : (sale.prescription?.patientName.isNotEmpty ?? false)
            ? sale.prescription!.patientName
            : 'Walk-in';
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
        '${DateFormat('d MMM, hh:mm a').format(sale.createdAt)} · $who · '
        '${sale.itemCount} item${sale.itemCount == 1 ? '' : 's'} · ${sale.createdByName}',
        maxLines: 2,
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
