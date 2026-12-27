import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../domain/models/sale_invoice.dart';
import '../../domain/models/sale_return.dart';
import '../../domain/services/bill_search.dart';
import '../../domain/services/billing_calculator.dart';
import '../../state/providers.dart';
import '../scenery/top_bar.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import 'invoice_view.dart';
import 'medicine_return_dialog.dart';
import 'return_dialog.dart';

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

  /// Searching every bill ever, not only the latest ones.
  bool _older = false;

  /// More than the first few of the bills found.
  bool _more = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setQuery(String v) => setState(() {
        _query = v.trim().toLowerCase();
        if (_query.isEmpty) _older = false;
        _more = false;
      });

  /// Without the bill: the customer names the medicine, it goes back to
  /// stock and the money back is on today's figures.
  Future<void> _returnWithoutBill() async {
    final choice = await showMedicineReturnDialog(context);
    if (choice == null || !mounted) return;
    final repo = ref.read(repositoryProvider)!;
    final id = repo.newId();
    final done = await untilSaved(
      context,
      () => repo.returnMedicines(
        id: id,
        lines: [choice.line],
        refundMode: choice.mode,
        customerName: choice.customerName,
      ),
    );
    if (done != null && mounted) {
      showMessage(context, 'Returned. Give back ${formatRupees(done.refundPaise)} (${done.refundMode.label}). Stock updated.');
    }
  }

  Future<void> _return(SaleInvoice sale) async {
    var bill = sale;
    if (_older) {
      // An old bill isn't followed live: see first what came back already.
      try {
        bill = await ref.read(repositoryProvider)!.watchSale(sale.id).first ?? sale;
      } catch (_) {
        // The return itself is checked against the store anyway.
      }
    }
    if (mounted) await showReturnDialog(context, ref, bill);
  }

  /// The bill a return came from, however old it is.
  Future<void> _openBill(String saleId) async {
    try {
      final sale = await ref.read(repositoryProvider)!.watchSale(saleId).first;
      if (mounted && sale != null) await showInvoice(context, sale);
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final recent = ref.watch(recentSalesProvider);
    final sales = _older
        ? ref.watch(salesInProvider(ref.watch(allTimeProvider))).whenData((p) => p.items)
        : recent;
    final since = DateTime.now().subtract(const Duration(days: returnsShownDays));
    final returnsAsync = ref.watch(recentReturnsProvider);
    final returns = [
      for (final r in returnsAsync.valueOrNull ?? const <SaleReturn>[])
        if (!r.createdAt.isBefore(since)) r,
    ];

    return Scaffold(
      appBar: const TopBar(title: Text('Returns')),
      body: PageBody(child: AsyncBody(
        value: sales,
        builder: (all) {
          final bills = [
            for (final s in all)
              if (!s.isCancelled && !s.fullyReturned && billMatches(s, _query)) s,
          ].take(_more ? 50 : 12).toList();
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
                  SearchBox(
                    key: const ValueKey('returns-search'),
                    controller: _search,
                    hint: 'Bill no., customer, mobile or medicine',
                    onChanged: _setQuery,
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
                          _BillRow(sale: bills[i], onReturn: () => _return(bills[i])),
                        ],
                      ]),
                    ),
                  if (!_more && bills.length == 12)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.xs),
                      child: Center(child: TextButton(onPressed: () => setState(() => _more = true), child: const Text('Show more bills'))),
                    ),
                  if (_query.isNotEmpty && !_older && (recent.valueOrNull?.length ?? 0) >= liveBills)
                    SearchOlderButton(onPressed: () => setState(() => _older = true)),
                  const SizedBox(height: Space.xl),
                  const SectionHeader('Returned in the last 30 days', icon: PhosphorIconsBold.arrowUUpLeft),
                  const SizedBox(height: Space.s),
                  if (returnsAsync.hasError && returns.isEmpty)
                    Card(child: Padding(padding: const EdgeInsets.all(Space.l), child: Text(friendlyError(returnsAsync.error!))))
                  else if (returnsAsync.isLoading && returns.isEmpty)
                    const Card(child: SizedBox(height: 56, child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))))
                  else if (returns.isEmpty)
                    const Card(child: Padding(padding: EdgeInsets.all(Space.l), child: Text('No returns yet.')))
                  else
                    Card(
                      key: const ValueKey('recent-returns'),
                      child: Column(children: [
                        for (var i = 0; i < returns.length; i++) ...[
                          if (i > 0) const Divider(height: 1, indent: Space.l, endIndent: Space.l),
                          ListTile(
                            onTap: returns[i].saleId.isEmpty ? null : () => _openBill(returns[i].saleId),
                            title: Text(
                                facts([
                                  returns[i].invoiceNumber.isEmpty ? 'Without bill' : returns[i].invoiceNumber,
                                  returns[i].customerName == SaleInvoice.walkIn ? 'Walk-in' : returns[i].customerName,
                                ]),
                                maxLines: 2,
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
      )),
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
        Flexible(child: Text(facts([sale.invoiceNumber, sale.shortCustomerName]), maxLines: 2, overflow: TextOverflow.ellipsis)),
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
