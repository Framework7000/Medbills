import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../domain/models/sale_invoice.dart';
import '../../domain/models/store_profile.dart';
import '../../domain/services/billing_calculator.dart';
import '../../domain/services/cash_change.dart';
import '../../domain/services/pack_units.dart';
import '../../platform/bill_share.dart';
import '../../platform/invoice_pdf.dart';
import '../../platform/whatsapp_bill.dart';
import '../../state/providers.dart';
import '../billing/bill_again.dart';
import '../billing/billing_screen.dart' show openBillEditor;
import '../scenery/top_bar.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import 'return_dialog.dart';

Future<void> showInvoice(BuildContext context, SaleInvoice sale, {bool justCompleted = false}) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => InvoiceScreen(saleId: sale.id, initial: sale, justCompleted: justCompleted),
  ));
}

class InvoiceScreen extends ConsumerWidget {
  const InvoiceScreen({super.key, required this.saleId, required this.initial, this.justCompleted = false});

  final String saleId;
  final SaleInvoice initial;
  final bool justCompleted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Followed by itself, not looked up in the latest 300: an older bill
    // must also show at once that it was cancelled or returned.
    final sale = ref.watch(saleProvider(saleId)).valueOrNull ?? initial;
    final store = ref.watch(storeProvider).valueOrNull ??
        StoreProfile(storeId: sale.storeId, name: 'MedBills Pharmacy');
    final user = ref.watch(currentUserProvider);
    final canChange = user != null && user.role.canCancelSales && !sale.isCancelled;

    // On a phone the buttons are icons only, so the title keeps its size.
    Widget action({required Key key, required String label, required IconData icon, required VoidCallback onPressed}) =>
        context.usesRail
            ? TextButton.icon(key: key, onPressed: onPressed, icon: Icon(icon), label: Text(label))
            : IconButton(key: key, tooltip: label, onPressed: onPressed, icon: Icon(icon));

    final page = Scaffold(
      appBar: TopBar(
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(justCompleted ? 'Sale complete' : (context.usesRail ? sale.invoiceNumber : 'Bill')),
        ),
        actions: [
          if (canChange && !sale.fullyReturned)
            action(
              key: const ValueKey('return-items'),
              onPressed: () => showReturnDialog(context, ref, sale),
              icon: PhosphorIconsBold.arrowUUpLeft,
              label: 'Return',
            ),
          if (canChange && !sale.hasReturns)
            action(
              key: const ValueKey('edit-bill'),
              onPressed: () async {
                final edited = await openBillEditor(context, ref, sale);
                if (edited != null && context.mounted) {
                  // Show the corrected bill in place of the old one.
                  await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
                    fullscreenDialog: true,
                    builder: (_) => InvoiceScreen(saleId: edited.id, initial: edited),
                  ));
                }
              },
              icon: PhosphorIconsBold.pencilSimple,
              label: 'Edit',
            ),
          if (canChange && !sale.hasReturns)
            IconButton(
              tooltip: 'Cancel this sale',
              icon: const Icon(PhosphorIconsBold.prohibit),
              onPressed: () => _cancel(context, ref, sale),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(Space.l),
              children: [
                if (justCompleted) _SavedBanner(sale: sale),
                _InvoiceActions(
                  sale: sale,
                  store: store,
                  // The customer wants the same medicines as last time.
                  onBillAgain: justCompleted || sale.isReplaced || sale.fullyReturned ? null : () => billAgain(context, ref, sale),
                ),
                const SizedBox(height: Space.l),
                PrintedOut(play: justCompleted, child: InvoicePaperView(sale: sale, store: store)),
              ],
            ),
          ),
        ),
      ),
    );
    void close() => Navigator.of(context).maybePop();
    // From the keyboard, straight on to the next customer.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): close,
        if (justCompleted) const SingleActivator(LogicalKeyboardKey.f2): close,
      },
      child: Focus(autofocus: true, skipTraversal: true, child: page),
    );
  }

  Future<void> _cancel(BuildContext context, WidgetRef ref, SaleInvoice sale) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _CancelSaleDialog(invoiceNumber: sale.invoiceNumber),
    );
    if (reason == null || !context.mounted) return;
    try {
      await ref.read(repositoryProvider)!.cancelSale(sale.id, reason);
      if (context.mounted) showMessage(context, '${sale.invoiceNumber} cancelled; stock returned.');
    } catch (e) {
      if (context.mounted) showMessage(context, friendlyError(e), error: true);
    }
  }
}

/// The moment a sale is saved: what to collect, and the change for a bigger
/// note.
class _SavedBanner extends StatelessWidget {
  const _SavedBanner({required this.sale});
  final SaleInvoice sale;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final pale = Colors.white.withValues(alpha: 0.85);
    // Medicines handed back on this bill come off what is collected.
    final toCollect = sale.payablePaise - sale.refundedPaise;
    final change = sale.paymentMode == PaymentMode.cash
        ? CashChange.forAmount(toCollect)
        : const <({int givenPaise, int backPaise})>[];
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.l),
      child: Container(
        padding: const EdgeInsets.all(Space.l),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.primary, Color.lerp(AppColors.primary, AppColors.accent, 0.7)!],
          ),
          boxShadow: [
            BoxShadow(color: AppColors.primary.withValues(alpha: 0.18), blurRadius: 20, offset: const Offset(0, 4)),
          ],
        ),
        child: Row(children: [
          // The tick draws itself once, the moment the sale is saved.
          const DrawnTick(size: 32, color: Colors.white),
          const SizedBox(width: Space.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(toCollect >= 0 ? 'Collect ${formatRupees(toCollect)}' : 'Give back ${formatRupees(-toCollect)}',
                  style: text.titleLarge?.copyWith(color: Colors.white)),
              Text('${sale.invoiceNumber} saved · ${sale.paymentLabel}', style: text.bodyMedium?.copyWith(color: pale)),
              if (change.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: Space.xs),
                  child: FactsText(
                    [for (final c in change) '${shortRupees(c.givenPaise)}: ${shortRupees(c.backPaise)} back'],
                    key: const ValueKey('cash-change'),
                    style: text.bodySmall?.copyWith(color: pale),
                  ),
                ),
            ]),
          ),
          if (context.isWide) ...[
            const SizedBox(width: Space.m),
            Tooltip(
              message: 'Esc',
              child: FilledButton(
                key: const ValueKey('next-bill'),
                onPressed: () => Navigator.of(context).maybePop(),
                style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: AppColors.primary),
                child: const Text('Next bill'),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

class _CancelSaleDialog extends StatefulWidget {
  const _CancelSaleDialog({required this.invoiceNumber});
  final String invoiceNumber;

  @override
  State<_CancelSaleDialog> createState() => _CancelSaleDialogState();
}

class _CancelSaleDialogState extends State<_CancelSaleDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reason = _reason.text.trim();
    return AlertDialog(
      title: Text('Cancel ${widget.invoiceNumber}?'),
      content: DialogBody(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('The invoice stays on record marked CANCELLED, its stock goes back to the batches, '
              'and any udhaar is reversed. This cannot be undone.'),
          const SizedBox(height: Space.m),
          TextField(
            controller: _reason,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Reason (required)'),
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: reason.isEmpty ? null : () => Navigator.pop(context, reason),
          child: const Text('Cancel sale'),
        ),
      ],
    );
  }
}

class _InvoiceActions extends StatefulWidget {
  const _InvoiceActions({required this.sale, required this.store, this.onBillAgain});
  final SaleInvoice sale;
  final StoreProfile store;
  final VoidCallback? onBillAgain;

  @override
  State<_InvoiceActions> createState() => _InvoiceActionsState();
}

class _InvoiceActionsState extends State<_InvoiceActions> {
  bool _busy = false;

  Future<void> _run(Future<bool> Function() action, String failure) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final ok = await action();
      if (!ok && mounted) showMessage(context, failure, error: true);
    } catch (e) {
      if (mounted) showMessage(context, '$failure (${friendlyError(e)})', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share(BillFormat format) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final saved = await shareBill(widget.sale, widget.store, format);
      if (!mounted) return;
      if (saved == null) {
        showMessage(context, 'Could not make the bill ${format == BillFormat.pdf ? 'PDF' : 'photo'}.', error: true);
      } else if (saved.isNotEmpty) {
        showMessage(context, 'Bill saved: $saved\nWhatsApp is opening — drag the file into the chat.');
      }
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sale = widget.sale;
    final store = widget.store;
    return Wrap(
      spacing: Space.s,
      runSpacing: Space.s,
      children: [
        PopupMenuButton<InvoicePaper>(
          enabled: !_busy,
          tooltip: 'Print',
          onSelected: (paper) =>
              _run(() => InvoicePdf.printInvoice(sale, store, paper: paper), 'Printing was cancelled or failed.'),
          itemBuilder: (_) => [
            for (final p in InvoicePaper.values) PopupMenuItem(value: p, child: Text('Print — ${p.label}')),
          ],
          child: IgnorePointer(
            child: FilledButton.icon(onPressed: _busy ? null : () {}, icon: const Icon(PhosphorIconsBold.printer), label: const Text('Print')),
          ),
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _run(() => InvoicePdf.save(sale, store), 'Could not save the PDF.'),
          icon: const Icon(PhosphorIconsBold.filePdf),
          label: const Text('PDF'),
        ),
        PopupMenuButton<String>(
          key: const ValueKey('whatsapp-menu'),
          enabled: !_busy,
          tooltip: 'Send on WhatsApp',
          onSelected: (v) => v == 'text'
              ? _run(() => WhatsAppBill.send(sale, store), 'Could not open WhatsApp.')
              : _share(v == 'pdf' ? BillFormat.pdf : BillFormat.photo),
          itemBuilder: (_) => const [
            PopupMenuItem(
                value: 'pdf', child: ListTile(leading: Icon(PhosphorIconsBold.filePdf), title: Text('Send bill as PDF'))),
            PopupMenuItem(
                value: 'photo', child: ListTile(leading: Icon(PhosphorIconsBold.image), title: Text('Send bill as photo'))),
            PopupMenuItem(
                value: 'text', child: ListTile(leading: Icon(PhosphorIconsBold.chatText), title: Text('Send as text message'))),
          ],
          child: IgnorePointer(
            child: OutlinedButton.icon(
              onPressed: _busy ? null : () {},
              icon: const Icon(PhosphorIconsBold.chatCircle),
              label: const Text('WhatsApp'),
            ),
          ),
        ),
        if (widget.onBillAgain != null)
          OutlinedButton.icon(
            key: const ValueKey('bill-again'),
            onPressed: _busy ? null : widget.onBillAgain,
            icon: const Icon(PhosphorIconsBold.repeat),
            label: const Text('Bill again'),
          ),
        if (_busy) const Padding(padding: EdgeInsets.all(Space.s), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
      ],
    );
  }
}

/// The invoice laid out like the printed copy, built from Flutter widgets.
class InvoicePaperView extends StatelessWidget {
  const InvoicePaperView({super.key, required this.sale, required this.store});
  final SaleInvoice sale;
  final StoreProfile store;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: AppColors.muted);
    final date = DateFormat('dd MMM yyyy, hh:mm a').format(sale.createdAt);
    String rate(double r) => r == r.roundToDouble() ? r.toStringAsFixed(0) : r.toStringAsFixed(1);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.l),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(store.name, style: text.titleLarge),
                if (store.fullAddress.isNotEmpty) Text(store.fullAddress, style: muted),
                if (store.gstin.isNotEmpty) Text('GSTIN ${store.gstin}', style: muted),
                if (store.drugLicenseNumbers.isNotEmpty) Text('D.L. ${store.drugLicenseNumbers}', style: muted),
              ]),
            ),
            const SizedBox(width: Space.m),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (sale.isReplaced)
                const Pill('OLD COPY · EDITED', foreground: AppColors.muted, background: AppColors.dangerContainer)
              else if (sale.isCancelled)
                const Pill('CANCELLED', foreground: AppColors.danger, background: AppColors.dangerContainer)
              else
                Pill('TAX INVOICE', foreground: AppColors.primary, background: AppColors.primaryContainer),
              const SizedBox(height: Space.xs),
              Text(sale.invoiceNumber, style: text.titleSmall),
              Text(date, style: muted),
            ]),
          ]),
          const Divider(height: Space.xl),
          Text('${sale.customerName}${sale.customerPhone.isEmpty ? '' : ' · ${sale.customerPhone}'}',
              style: text.bodyMedium),
          Text('Paid by ${sale.paymentLabel} · billed by ${sale.createdByName}', style: muted),
          if (sale.isEdited)
            Text(
              'Edited by ${sale.editedByName ?? '-'}'
              '${sale.editedAt == null ? '' : ' on ${DateFormat('dd MMM yyyy, hh:mm a').format(sale.editedAt!)}'}',
              key: const ValueKey('edited-note'),
              style: muted,
            ),
          if (sale.prescription != null)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: Text(
                'Rx: ${sale.prescription!.patientName} (${sale.prescription!.patientPhone}) · '
                'Dr. ${sale.prescription!.doctorName}, Reg. ${sale.prescription!.doctorRegistrationNumber}',
                style: muted,
              ),
            ),
          const SizedBox(height: Space.m),
          for (final (i, line) in sale.lines.indexed) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.s),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(line.name, style: text.bodyLarge),
                    FactsText(
                      [
                        'Batch ${line.batchNumber}',
                        'Exp ${DateFormat('MM/yy').format(line.expiryDate)}',
                        'HSN ${line.hsnCode}',
                        'GST ${rate(line.gstRate)}%',
                      ],
                      style: muted,
                    ),
                    Text(
                      '${line.unitsPerPack > 1 ? PackUnits.describe(line.quantity, line.unitsPerPack) : line.quantity} '
                      '@ ${formatRupees(line.ratePaise)}${line.unitsPerPack > 1 ? '/pack' : ''}'
                      '${line.ratePaise < line.mrpPaise ? ' (MRP ${formatRupees(line.mrpPaise)})' : ''}',
                      style: muted,
                    ),
                    if (sale.returnedOf(i) > 0)
                      Text(
                        'Returned ${PackUnits.describe(sale.returnedOf(i), line.unitsPerPack)}',
                        style: text.bodySmall?.copyWith(color: AppColors.warning),
                      ),
                  ]),
                ),
                const SizedBox(width: Space.m),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  if (line.discountPaise > 0)
                    Text(formatRupees(line.mrpLinePaise),
                        style: muted?.copyWith(decoration: TextDecoration.lineThrough)),
                  Text(formatRupees(line.lineTotalPaise), style: text.bodyLarge),
                ]),
              ]),
            ),
            const Divider(),
          ],
          const SizedBox(height: Space.s),
          for (final slab in sale.slabs)
            // Breaks before the bracket, never inside it.
            AmountRow('GST ${rate(slab.rate)}% on ${formatRupees(slab.taxablePaise)} '
                '${'(CGST ${formatRupees(slab.cgstPaise)} + SGST ${formatRupees(slab.sgstPaise)})'.replaceAll(' ', '\u00A0')}',
                formatRupees(slab.gstPaise)),
          AmountRow('Taxable value', formatRupees(sale.taxablePaise)),
          if (sale.discountPaise > 0) ...[
            AmountRow('MRP total', formatRupees(sale.mrpTotalPaise)),
            AmountRow('Discount', '−${formatRupees(sale.discountPaise)}'),
          ],
          AmountRow('Total (incl. GST)', formatRupees(sale.grossPaise)),
          if (sale.roundOffPaise != 0) AmountRow('Round off', formatRupees(sale.roundOffPaise)),
          const Divider(height: Space.l),
          AmountRow('Amount payable', formatRupees(sale.payablePaise), emphasis: true),
          if (sale.refundedPaise > 0) ...[
            AmountRow('Returned (refunded)', '−${formatRupees(sale.refundedPaise)}'),
            AmountRow('Net after returns', formatRupees(sale.payablePaise - sale.refundedPaise), emphasis: true),
          ],
          if (sale.isCancelled) ...[
            const SizedBox(height: Space.m),
            Text(
              'Cancelled by ${sale.cancelledByName ?? '-'}'
              '${sale.cancelledAt == null ? '' : ' on ${DateFormat('dd MMM yyyy, hh:mm a').format(sale.cancelledAt!)}'}: '
              '${sale.cancellationReason ?? ''}',
              style: text.bodyMedium?.copyWith(color: AppColors.danger),
            ),
          ],
        ]),
      ),
    );
  }
}
