import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../domain/models/batch.dart';
import '../../domain/models/sale_return.dart';
import '../../domain/services/billing_calculator.dart';
import '../../domain/services/loose_return.dart';
import '../../domain/services/pack_units.dart';
import '../../domain/services/stock_summary.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// What the pharmacist chose in [showMedicineReturnDialog].
class MedicineReturnChoice {
  const MedicineReturnChoice({required this.line, required this.mode, required this.customerName});
  final ReturnLine line;
  final RefundMode mode;
  final String customerName;
}

/// A medicine handed back without its bill: which medicine, which batch,
/// how many, how much goes back. [onBill]: it is being added to the bill
/// being made (no refund choice — it comes off that bill).
Future<MedicineReturnChoice?> showMedicineReturnDialog(BuildContext context, {bool onBill = false}) =>
    showDialog<MedicineReturnChoice>(context: context, builder: (_) => _MedicineReturnDialog(onBill: onBill));

class _MedicineReturnDialog extends ConsumerStatefulWidget {
  const _MedicineReturnDialog({required this.onBill});
  final bool onBill;

  @override
  ConsumerState<_MedicineReturnDialog> createState() => _MedicineReturnDialogState();
}

class _MedicineReturnDialogState extends ConsumerState<_MedicineReturnDialog> {
  final _search = TextEditingController();
  final _amount = TextEditingController();
  final _name = TextEditingController();
  String _query = '';
  StockSummary? _stock;
  Batch? _batch;
  int _packs = 1;
  int _loose = 0;
  bool _amountTyped = false;
  RefundMode _mode = RefundMode.cash;
  String? _error;

  @override
  void dispose() {
    _search.dispose();
    _amount.dispose();
    _name.dispose();
    super.dispose();
  }

  int get _perPack => _stock == null || _stock!.medicine.unitsPerPack < 1 ? 1 : _stock!.medicine.unitsPerPack;
  int get _units => _packs * _perPack + _loose;

  void _refreshAmount() {
    if (_amountTyped || _stock == null || _batch == null) return;
    final paise = LooseReturn.mrpValuePaise(medicine: _stock!.medicine, batch: _batch!, units: _units);
    _amount.text = formatRupees(paise, symbol: false).replaceAll(',', '');
  }

  void _pick(StockSummary s) {
    setState(() {
      _stock = s;
      // The batch most likely sold: one still in stock, nearest expiry; else the newest.
      _batch = s.sellableBatches.firstOrNull ?? (s.batches.isEmpty ? null : s.batches.last);
      _packs = 1;
      _loose = 0;
      _amountTyped = false;
      _error = null;
    });
    _refreshAmount();
  }

  void _done() {
    final stock = _stock, batch = _batch;
    if (stock == null || batch == null) {
      setState(() => _error = 'Choose the medicine and its batch.');
      return;
    }
    if (_units <= 0) {
      setState(() => _error = 'Choose how many came back.');
      return;
    }
    final paise = parseRupeesToPaise(_amount.text);
    if (paise == null || paise < 0) {
      setState(() => _error = 'Type the amount going back.');
      return;
    }
    Navigator.of(context).pop(MedicineReturnChoice(
      line: LooseReturn.line(medicine: stock.medicine, batch: batch, units: _units, refundPaise: paise),
      mode: _mode,
      customerName: _name.text.trim(),
    ));
  }

  Widget _stepper(String label, int value, ValueChanged<int> onChanged, {required String keyName}) {
    final text = Theme.of(context).textTheme;
    return Row(children: [
      Expanded(child: Text(label, style: text.bodyMedium)),
      Container(
        height: 36,
        decoration: BoxDecoration(
          color: AppColors.scaffold,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            key: ValueKey('$keyName-less'),
            tooltip: 'Less',
            iconSize: 16,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
            color: AppColors.primary,
            icon: const Icon(PhosphorIconsBold.minus),
            onPressed: value <= 0 ? null : () => onChanged(value - 1),
          ),
          SizedBox(width: 36, child: RollingText('$value', textAlign: TextAlign.center, style: text.titleSmall)),
          IconButton(
            key: ValueKey('$keyName-more'),
            tooltip: 'More',
            iconSize: 16,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
            color: AppColors.primary,
            icon: const Icon(PhosphorIconsBold.plus),
            onPressed: () => onChanged(value + 1),
          ),
        ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final index = ref.watch(stockIndexProvider).valueOrNull ?? const <String, StockSummary>{};
    final stock = _stock;

    final Widget body;
    if (stock == null) {
      final q = _query;
      final matches = q.isEmpty
          ? const <StockSummary>[]
          : (index.values.where((s) {
              final m = s.medicine;
              return m.name.toLowerCase().contains(q) ||
                  m.genericName.toLowerCase().contains(q) ||
                  m.manufacturer.toLowerCase().contains(q);
            }).toList()
                ..sort((a, b) => a.medicine.name.compareTo(b.medicine.name)))
              .take(8)
              .toList();
      body = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          key: const ValueKey('return-medicine-search'),
          controller: _search,
          autofocus: true,
          decoration: const InputDecoration(
            prefixIcon: Icon(PhosphorIconsBold.magnifyingGlass),
            hintText: 'Medicine name',
          ),
          onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
        ),
        const SizedBox(height: Space.s),
        if (q.isNotEmpty && matches.isEmpty)
          Padding(padding: const EdgeInsets.all(Space.m), child: Text('No medicine matches "$q".'))
        else
          for (final s in matches)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: Space.s),
              leading: MedicineIcon(name: s.medicine.name, packLabel: s.medicine.packSizeLabel, size: 28),
              title: Text(s.medicine.name, overflow: TextOverflow.ellipsis),
              subtitle: Text(s.medicine.packSizeLabel, overflow: TextOverflow.ellipsis),
              onTap: () => _pick(s),
            ),
      ]);
    } else {
      final m = stock.medicine;
      body = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          MedicineIcon(name: m.name, packLabel: m.packSizeLabel, size: 28),
          const SizedBox(width: Space.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(m.name, style: text.titleSmall, overflow: TextOverflow.ellipsis),
              Text(m.packSizeLabel, style: text.bodySmall?.copyWith(color: AppColors.muted)),
            ]),
          ),
          TextButton(onPressed: () => setState(() => _stock = null), child: const Text('Change')),
        ]),
        const SizedBox(height: Space.m),
        Text('Batch', style: text.labelLarge),
        const SizedBox(height: Space.xs),
        if (stock.batches.isEmpty)
          const Text('This medicine has no batch yet; receive it in Purchases first.')
        else
          Wrap(spacing: Space.s, runSpacing: Space.s, children: [
            for (final (i, b) in stock.batches.indexed)
              ChoiceChip(
                key: ValueKey('return-batch-$i'),
                label: Text('${b.batchNumber} · ${DateFormat('MM/yy').format(b.expiryDate)}'),
                selected: _batch?.id == b.id,
                onSelected: (_) {
                  setState(() => _batch = b);
                  _refreshAmount();
                },
              ),
          ]),
        const SizedBox(height: Space.m),
        _stepper(_perPack > 1 ? 'Packs (${m.packSizeLabel})' : 'Quantity', _packs, (v) {
          setState(() => _packs = v);
          _refreshAmount();
        }, keyName: 'return-packs'),
        if (_perPack > 1) ...[
          const SizedBox(height: Space.s),
          _stepper('Loose', _loose, (v) {
            setState(() => _loose = v.clamp(0, _perPack - 1));
            _refreshAmount();
          }, keyName: 'return-loose'),
        ],
        const SizedBox(height: Space.xs),
        Text(_units == 0 ? 'Nothing chosen' : 'Back to stock: ${PackUnits.describeFor(_units, _perPack, m.packSizeLabel)}',
            style: text.bodySmall?.copyWith(color: AppColors.muted)),
        const SizedBox(height: Space.m),
        TextField(
          key: const ValueKey('return-amount'),
          controller: _amount,
          decoration: InputDecoration(
            labelText: widget.onBill ? 'Comes off the bill (₹)' : 'Give back (₹)',
            prefixText: '₹ ',
            helperText: 'At MRP; change it if the customer paid less.',
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,7}(\.\d{0,2})?'))],
          onChanged: (_) => _amountTyped = true,
        ),
        if (!widget.onBill) ...[
          const SizedBox(height: Space.m),
          Wrap(spacing: Space.s, children: [
            for (final mode in const [RefundMode.cash, RefundMode.upi])
              ChoiceChip(
                key: ValueKey('return-mode-${mode.name}'),
                label: Text(mode.label),
                selected: _mode == mode,
                onSelected: (_) => setState(() => _mode = mode),
              ),
          ]),
          const SizedBox(height: Space.s),
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Customer name (optional)'),
            textCapitalization: TextCapitalization.words,
          ),
        ],
      ]);
    }

    return AlertDialog(
      title: Text(widget.onBill ? 'Return medicine on this bill' : 'Return medicine'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            body,
            if (_error != null) ...[
              const SizedBox(height: Space.s),
              Text(_error!, style: text.bodySmall?.copyWith(color: AppColors.danger)),
            ],
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back')),
        if (stock != null)
          FilledButton(
            key: const ValueKey('return-done'),
            onPressed: _done,
            child: Text(widget.onBill ? 'Add to bill' : 'Return'),
          ),
      ],
    );
  }
}
