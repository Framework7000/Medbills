import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../domain/services/billing_calculator.dart';
import '../../domain/services/medicine_sales.dart';
import '../../domain/services/pack_units.dart';
import '../inventory/inventory_screen.dart' show MedicineDetailScreen;
import '../theme.dart';
import '../widgets/common.dart';

enum _Sort {
  units('Most sold'),
  amount('Highest amount'),
  name('A to Z');

  const _Sort(this.label);
  final String label;
}

/// Every medicine sold in the Reports period, not just the top ten: how
/// much of each went out, on how many bills, for how much. Search a name,
/// sort, tap one for its whole story.
class SoldMedicinesScreen extends StatefulWidget {
  const SoldMedicinesScreen({super.key, required this.rows, required this.periodLabel, this.labels = const {}});
  final List<MedicineSale> rows;
  /// Pack label per medicine id, so bottles show as bottles.
  final Map<String, String> labels;
  final String periodLabel;

  @override
  State<SoldMedicinesScreen> createState() => _SoldMedicinesScreenState();
}

class _SoldMedicinesScreenState extends State<SoldMedicinesScreen> {
  _Sort _sort = _Sort.units;
  String _query = '';
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final all = widget.rows;
    final sorted = switch (_sort) {
      _Sort.units => MedicineSales.byUnits(all),
      _Sort.amount => MedicineSales.byAmount(all),
      _Sort.name => MedicineSales.byName(all),
    };
    final shown = MedicineSales.search(sorted, _query);
    final total = all.fold<int>(0, (s, r) => s + r.valuePaise);
    final profit = all.fold<int>(0, (s, r) => s + r.profitPaise);

    return Scaffold(
      appBar: AppBar(title: const Text('Medicines sold')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: ListView(
            padding: const EdgeInsets.all(Space.l),
            children: [
              Text(widget.periodLabel, key: const ValueKey('sold-period'), style: text.titleMedium),
              const SizedBox(height: 2),
              Text(
                '${all.length} medicine${all.length == 1 ? '' : 's'} · ${formatRupees(total)} · profit ${formatRupees(profit)}',
                key: const ValueKey('sold-total'),
                style: text.bodyMedium?.copyWith(color: AppColors.muted),
              ),
              const SizedBox(height: Space.m),
              TextField(
                key: const ValueKey('sold-search'),
                controller: _search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass),
                  hintText: 'Search a medicine',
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
                onChanged: (v) => setState(() => _query = v),
              ),
              const SizedBox(height: Space.s),
              Wrap(spacing: Space.s, children: [
                for (final s in _Sort.values)
                  ChoiceChip(
                    key: ValueKey('sort-${s.name}'),
                    label: Text(s.label),
                    selected: _sort == s,
                    onSelected: (_) => setState(() => _sort = s),
                  ),
              ]),
              const SizedBox(height: Space.m),
              if (shown.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.l),
                    child: Text(all.isEmpty ? 'No sales in this period.' : 'No medicine matches "$_query".'),
                  ),
                )
              else
                Card(
                  key: const ValueKey('sold-list'),
                  child: Column(children: [
                    for (final (i, r) in shown.indexed) ...[
                      if (i > 0) const Divider(height: 1, indent: Space.l, endIndent: Space.l),
                      ListTile(
                        key: ValueKey('sold-${r.medicineId}'),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => MedicineDetailScreen(medicineId: r.medicineId),
                        )),
                        leading: MedicineIcon(name: r.name, packLabel: widget.labels[r.medicineId] ?? '', size: 28),
                        title: Text(r.name, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          [
                            '${r.bills} bill${r.bills == 1 ? '' : 's'}',
                            if (r.perPack > 1) '${r.units} units',
                            'profit ${formatRupees(r.profitPaise)}',
                          ].join(' · '),
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(PackUnits.describeFor(r.units, r.perPack, widget.labels[r.medicineId] ?? ''), style: text.titleSmall),
                            Text(formatRupees(r.valuePaise), style: text.bodySmall?.copyWith(color: AppColors.muted)),
                          ],
                        ),
                      ),
                    ],
                  ]),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
