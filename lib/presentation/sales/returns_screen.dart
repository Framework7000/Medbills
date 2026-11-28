import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../domain/models/sale_invoice.dart';
import '../../domain/models/sale_return.dart';
import '../../domain/services/billing_calculator.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'invoice_view.dart';
import 'medicine_return_dialog.dart';
import 'return_dialog.dart';

/// Returns made in the last 30 days, newest first.
final recentReturnsProvider = FutureProvider.autoDispose<List<SaleReturn>>((ref) async {
  final repo = ref.watch(repositoryProvider);
  if (repo == null) return const [];
  final now = DateTime.now();
  return repo.returnsBetween(now.subtract(const Duration(days: 30)), now.add(const Duration(minutes: 1)));
});

/// A customer brings medicines back: find their bill (number, name, mobile
/// or a medicine on it), choose what comes back, done. Recent returns below.
class ReturnsScreen extends ConsumerStatefulWidget {
  const ReturnsScreen({super.key});

  @override
  ConsumerState<ReturnsScreen> createState() => _ReturnsScreenState();
}

class _ReturnsScreenState extends ConsumerState<ReturnsScreen> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static bool _matches(SaleInvoice s, String q) {
    if (q.isEmpty) return true;
    final digits = q.replaceAll(RegExp(r'\D'), '');
    return s.invoiceNumber.toLowerCase().contains(q) ||
        s.customerName.toLowerCase().contains(q) ||
        (digits.length >= 3 && s.customerPhone.replaceAll(RegExp(r'\D'), '').contains(digits)) ||
        s.lines.any((l) => l.name.toLowerCase().contains(q));
  }

  /// Without the bill: the customer names the medicine, it goes back to
  /// stock and the money back is on today's figures.
  Future<void> _returnWithoutBill() async {
    final choice = await showMedicineReturnDialog(context);
    if (choice == null || !mounted) return;
    try {
      final done = await ref.read(repositoryProvider)!.returnMedicines(
            lines: [choice.line],
            refundMode: choice.mode,
            customerName: choice.customerName,
          );
      if (mounted) {
        showMessage(context, 'Returned. Give back ${formatRupees(done.refundPaise)} (${done.refundMode.label}). Stock updated.');
      }
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), error: true);
    }
    ref.invalidate(recentReturnsProvider);
  }

  Future<void> _return(SaleInvoice sale) async {
    await showReturnDialog(context, ref, sale);
    ref.invalidate(recentReturnsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sales = ref.watch(recentSalesProvider);
    final returns = ref.watch(recentReturnsProvider).valueOrNull ?? const <SaleReturn>[];
    final byId = {for (final s in sales.valueOrNull ?? const <SaleInvoice>[]) s.id: s};

    return Scaffold(
      appBar: AppBar(title: const Text('Returns')),
      body: AsyncBody(
        value: sales,
        builder: (all) {
          final bills = [
            for (final s in all)
              if (!s.isCancelled && !s.fullyReturned && _matches(s, _query)) s,
          ].take(50).toList();
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: ListView(
                padding: const EdgeInsets.all(Space.l),
                children: [
                  // Most customers don't remember the bill: start from the medicine.
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(Space.l),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('Return medicine', style: text.titleMedium),
                            const SizedBox(height: 2),
                            Text('No bill needed: choose the medicine, how many, and the money back.',
                                style: text.bodySmall?.copyWith(color: AppColors.muted)),
                          ]),
                        ),
                        const SizedBox(width: Space.m),
                        FilledButton(
                          key: const ValueKey('return-medicine'),
                          onPressed: _returnWithoutBill,
                          child: const Text('Return medicine'),
                        ),
                      ]),
                    ),
                  ),
                  const SizedBox(height: Space.xl),
                  const SectionHeader('Or find the bill', icon: PhosphorIconsBold.receipt),
                  const SizedBox(height: Space.s),
                  TextField(
                    key: const ValueKey('returns-search'),
                    controller: _search,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass),
                      hintText: 'Bill no., customer, mobile or medicine',
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear',
                              icon: const Icon(PhosphorIconsBold.x),
                              onPressed: () => setState(() {
                                _search.clear();
                                _query = '';
                              }),
                            ),
                    ),
                    onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
                  ),
                  const SizedBox(height: Space.m),
                  if (bills.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(Space.l),
                        child: Text(_query.isEmpty ? 'No bills yet.' : 'No bill matches "$_query".'),
                      ),
                    )
                  else
                    Card(
                      child: Column(children: [
                        for (var i = 0; i < bills.length; i++) ...[
                          if (i > 0) const Divider(height: 1, indent: Space.l, endIndent: Space.l),
                          FadeSlideIn(index: i, child: _BillRow(sale: bills[i], onReturn: () => _return(bills[i]))),
                        ],
                      ]),
                    ),
                  const SizedBox(height: Space.xl),
                  const SectionHeader('Returned in the last 30 days', icon: PhosphorIconsBold.arrowUUpLeft),
                  const SizedBox(height: Space.s),
                  if (returns.isEmpty)
                    const Card(child: Padding(padding: EdgeInsets.all(Space.l), child: Text('No returns yet.')))
                  else
                    Card(
                      key: const ValueKey('recent-returns'),
                      child: Column(children: [
                        for (var i = 0; i < returns.length; i++) ...[
                          if (i > 0) const Divider(height: 1, indent: Space.l, endIndent: Space.l),
                          ListTile(
                            onTap: byId[returns[i].saleId] == null ? null : () => showInvoice(context, byId[returns[i].saleId]!),
                            title: Text(
                                '${returns[i].invoiceNumber.isEmpty ? 'Without bill' : returns[i].invoiceNumber} · ${returns[i].customerName}',
                                overflow: TextOverflow.ellipsis),
                            subtitle: Text(
                              '${DateFormat('d MMM, hh:mm a').format(returns[i].createdAt)} · '
                              '${returns[i].lines.map((l) => l.name).join(', ')}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Text(formatRupees(returns[i].refundPaise),
                                style: text.titleSmall?.copyWith(color: AppColors.danger)),
                          ),
                        ],
                      ]),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _BillRow extends StatelessWidget {
  const _BillRow({required this.sale, required this.onReturn});
  final SaleInvoice sale;
  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final names = sale.lines.map((l) => l.name).join(', ');
    return ListTile(
      onTap: onReturn,
      title: Row(children: [
        Flexible(child: Text('${sale.invoiceNumber} · ${sale.customerName}', overflow: TextOverflow.ellipsis)),
        if (sale.hasReturns) ...[
          const SizedBox(width: Space.s),
          const Pill('Part returned', foreground: AppColors.warning, background: AppColors.warningContainer),
        ],
      ]),
      subtitle: Text('${DateFormat('d MMM, hh:mm a').format(sale.createdAt)} · $names', maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(formatRupees(sale.payablePaise), style: text.titleSmall),
        // A phone taps the row; a wide screen also gets the button.
        if (MediaQuery.sizeOf(context).width > 600) ...[
          const SizedBox(width: Space.m),
          OutlinedButton(key: ValueKey('return-${sale.id}'), onPressed: onReturn, child: const Text('Return')),
        ],
      ]),
    );
  }
}
