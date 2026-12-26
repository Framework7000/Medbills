import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/global_catalogue_repository.dart';
import '../../domain/models/medicine.dart';
import '../../domain/models/schedule_type.dart';
import '../../domain/services/pack_units.dart';
import '../../domain/services/stock_summary.dart';
import '../../state/providers.dart';
import '../inventory/medicine_edit_dialog.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Choose a medicine from the store, the master catalogue (it is added to
/// the store when stock is received), or create a new one.
Future<PickedMedicine?> pickMedicine(BuildContext context, {String initialQuery = ''}) =>
    showDialog<PickedMedicine>(context: context, builder: (_) => _MedicinePicker(initialQuery: initialQuery));

class PickedMedicine {
  const PickedMedicine(this.medicine, this.referenceMrpPaise);
  final Medicine medicine;
  final int referenceMrpPaise;
}

class _MedicinePicker extends ConsumerStatefulWidget {
  const _MedicinePicker({this.initialQuery = ''});
  final String initialQuery;

  @override
  ConsumerState<_MedicinePicker> createState() => _MedicinePickerState();
}

class _MedicinePickerState extends ConsumerState<_MedicinePicker> {
  late final _query = TextEditingController(text: widget.initialQuery);

  /// What was found in the list of all India, and for which words.
  (String, List<CatalogueEntry>)? _india;
  bool _indiaReady = false;
  Timer? _ask;

  String get _words => _query.text.trim().toLowerCase();

  @override
  void initState() {
    super.initState();
    unawaited(_searchIndia());
  }

  @override
  void dispose() {
    _ask?.cancel();
    _query.dispose();
    super.dispose();
  }

  /// The shop's own medicines come at once; the big list is asked as soon as
  /// the typing stops for a moment.
  void _typed() {
    setState(() {});
    _ask?.cancel();
    _ask = Timer(const Duration(milliseconds: 120), () => unawaited(_searchIndia()));
  }

  Future<void> _searchIndia() async {
    final india = await ref.read(indiaSearchProvider.future);
    if (!mounted) return;
    if (!_indiaReady) setState(() => _indiaReady = true);
    // Only once the words say enough to be useful.
    final words = _words;
    if (words.length < 3 || india == null || _india?.$1 == words) return;
    final found = await india.search(words);
    if (mounted && words == _words) setState(() => _india = (words, found));
  }

  Future<void> _createNew() async {
    final repo = ref.read(repositoryProvider)!;
    final draft = Medicine(
      id: repo.newMedicineId(),
      storeId: repo.storeId,
      name: _query.text.trim(),
      genericName: '',
      manufacturer: '',
      type: '',
      packSizeLabel: '',
      unitsPerPack: 1,
      hsnCode: '3004',
      gstRate: 5.0,
      scheduleType: ScheduleType.unknown,
      minStock: 0,
      shelfLocation: '',
      updatedAt: DateTime.now(),
    );
    final created = await showMedicineEditor(context, initial: draft, isNew: true, save: false);
    if (created != null && mounted) Navigator.pop(context, PickedMedicine(created, 0));
  }

  /// A medicine from the all-India list isn't hand-checked: the pharmacist
  /// confirms its schedule, GST and pack before it joins the store.
  Future<void> _confirmFromIndia(CatalogueEntry e) async {
    final confirmed = await showMedicineEditor(context, initial: e.medicine, isNew: true, save: false);
    if (confirmed != null && mounted) Navigator.pop(context, PickedMedicine(confirmed, e.referenceMrpPaise));
  }

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(stockIndexProvider).valueOrNull ?? const <String, StockSummary>{};
    final catalogue = ref.watch(catalogueProvider);
    ref.watch(indiaSearchProvider); // stays open while this is
    final q = _words;
    // They come by name already.
    final storeMatches = [
      for (final s in index.values)
        if (q.isEmpty || s.nameKey.contains(q) || s.medicine.genericName.toLowerCase().contains(q)) s,
    ];
    final inStoreCatalogueIds = index.values.map((s) => s.medicine.catalogueId ?? s.medicine.id).toSet();
    final List<CatalogueEntry> catalogueMatches = q.isEmpty
        ? const []
        : catalogue.search(q).where((e) => !inStoreCatalogueIds.contains(e.medicine.id)).toList();
    final shownNames = {...storeMatches.map((s) => s.nameKey), ...catalogueMatches.map((e) => e.medicine.name.toLowerCase())};
    // While more is typed, what was found for the letters before stays as
    // long as it still fits.
    final last = _india, looking = q.length >= 3 && last?.$1 != q;
    final List<CatalogueEntry> indiaMatches = q.length < 3 || last == null || !q.startsWith(last.$1)
        ? const []
        : last.$2
            .where((e) => !inStoreCatalogueIds.contains(e.medicine.id) && !shownNames.contains(e.medicine.name.toLowerCase()))
            .where((e) => !looking || e.medicine.name.toLowerCase().contains(q))
            .toList();
    final text = Theme.of(context).textTheme;

    return AlertDialog(
      title: const Text('Choose medicine'),
      contentPadding: const EdgeInsets.fromLTRB(Space.xl, Space.l, Space.xl, 0),
      content: SizedBox(
        width: 480,
        height: 460,
        child: Column(children: [
          SearchBox(controller: _query, autofocus: true, hint: 'Search brand or generic', onChanged: (_) => _typed()),
          const SizedBox(height: Space.s),
          Expanded(
            child: ListView(children: [
              if (storeMatches.isNotEmpty) Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.s),
                child: Text('In your store', style: text.labelLarge?.copyWith(color: AppColors.muted)),
              ),
              for (final s in storeMatches.take(50))
                ListTile(
                  dense: true,
                  title: Text(s.medicine.name, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${s.medicine.packSizeLabel} · ${PackUnits.describeFor(s.sellableUnits, s.medicine.unitsPerPack, s.medicine.packSizeLabel)} in stock',
                      overflow: TextOverflow.ellipsis),
                  onTap: () => Navigator.pop(
                    context,
                    PickedMedicine(s.medicine, s.nextBatch?.mrpPaise ?? (s.batches.isEmpty ? 0 : s.batches.last.mrpPaise)),
                  ),
                ),
              if (catalogueMatches.isNotEmpty) Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.s),
                child: Text('Master catalogue (adds to your store)', style: text.labelLarge?.copyWith(color: AppColors.muted)),
              ),
              for (final e in catalogueMatches.take(50))
                ListTile(
                  dense: true,
                  title: Text(e.medicine.name, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${e.medicine.manufacturer} · ${e.medicine.packSizeLabel}', overflow: TextOverflow.ellipsis),
                  trailing: const Icon(PhosphorIconsBold.plus, size: 18),
                  onTap: () => Navigator.pop(context, PickedMedicine(e.medicine, e.referenceMrpPaise)),
                ),
              if (indiaMatches.isNotEmpty) Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.s),
                child: Text('All medicines in India (check before first sale)',
                    style: text.labelLarge?.copyWith(color: AppColors.muted)),
              ),
              for (final e in indiaMatches)
                ListTile(
                  dense: true,
                  title: Text(e.medicine.name, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${e.medicine.genericName} · ${e.medicine.manufacturer} · ${e.medicine.packSizeLabel}',
                      maxLines: 2, overflow: TextOverflow.ellipsis),
                  trailing: const Icon(PhosphorIconsBold.plus, size: 18),
                  onTap: () => _confirmFromIndia(e),
                ),
              if (q.length >= 3 && !_indiaReady)
                const Padding(
                  padding: EdgeInsets.all(Space.m),
                  child: Text('Loading all medicines in India…', textAlign: TextAlign.center),
                ),
              if (storeMatches.isEmpty && catalogueMatches.isEmpty && indiaMatches.isEmpty && _indiaReady && (!looking || q.length < 3))
                const Padding(
                  padding: EdgeInsets.all(Space.xl),
                  child: Text('Nothing found. Create it as a new medicine.', textAlign: TextAlign.center),
                ),
            ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        OutlinedButton.icon(onPressed: _createNew, icon: const Icon(PhosphorIconsBold.plus), label: const Text('New medicine')),
      ],
    );
  }
}

