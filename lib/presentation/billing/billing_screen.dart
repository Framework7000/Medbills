import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/pharmacy_repository.dart';
import '../../domain/models/customer_credit.dart';
import '../../domain/models/sale_invoice.dart';
import '../../domain/models/sale_return.dart';
import '../../domain/models/scan_link.dart';
import '../../domain/services/billing_calculator.dart';
import '../../domain/services/gs1_parser.dart';
import '../../domain/services/pack_units.dart';
import '../../domain/services/sale_edit.dart';
import '../../domain/services/schedule_h1_compliance.dart';
import '../../domain/services/stock_summary.dart';
import '../../platform/device_features.dart';
import '../../platform/scan_target_memory.dart';
import '../../state/cart.dart';
import '../../state/providers.dart';
import '../customers/customer_dialogs.dart';
import '../scan/barcode_scanner_screen.dart';
import '../scan/scan_billing.dart';
import '../scan/scan_flows.dart';
import '../sales/invoice_view.dart';
import '../sales/medicine_return_dialog.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'price_dialogs.dart';
import 'prescription_dialog.dart';
import 'quantity_dialog.dart';

class BillingScreen extends ConsumerStatefulWidget {
  const BillingScreen({super.key, this.editMode = false});

  /// Correcting a completed bill (see [openBillEditor]): no phone link, no
  /// scanning — search to add, change or remove lines, then save.
  final bool editMode;

  @override
  ConsumerState<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends ConsumerState<BillingScreen> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  bool _checkingOut = false;

  // Phone → this counter link.
  ScanStation? _station;
  PharmacyRepository? _stationRepo;
  StreamSubscription<List<ScanEvent>>? _scanSub;
  Timer? _heartbeat;
  final _handledScans = <String>{};
  Timer? _relisten;
  bool _linkLost = false;

  /// What each phone scan put on this bill (units by batch), to undo exactly that.
  final _appliedByEvent = <String, Map<String, int>>{};

  /// Phone scans on a bill that has been saved: too late to undo.
  final _billedScans = <String>{};

  /// The scans as last heard, and those that came while they could not be
  /// put on a bill (see [_onRemoteScans]).
  List<ScanEvent> _latestScans = const [];
  final _waitingScans = <String>{};
  final _incoming = <_IncomingScan>[];
  final _incomingTimers = <String, Timer>{};

  @override
  void initState() {
    super.initState();
    // A Windows/Mac counter listens for the phone the moment MedBills opens,
    // under the same name as last time — nobody has to switch it on.
    if (!DeviceFeatures.isPhone && !widget.editMode) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _autoStartStation());
      ref.listenManual(stockIndexProvider, (_, stock) {
        if (stock.hasValue && _waitingScans.isNotEmpty) _onRemoteScans(_latestScans);
      });
    }
  }

  Future<void> _autoStartStation() async {
    try {
      if (!mounted || _station != null || await CounterMemory.isOff()) return;
      final saved = await CounterMemory.load();
      if (!mounted || _station != null) return;
      await _startStation(id: saved?.$1, name: saved?.$2 ?? '${DeviceFeatures.label} counter', quiet: true);
    } catch (_) {
      // Receiving can still be switched on by hand from Scan (F3).
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _stopStation(notify: false);
    for (final t in _incomingTimers.values) {
      t.cancel();
    }
    super.dispose();
  }

  // ------------------------------------------------------------- scanning

  ScanFeedback _addScanned(StockSummary stock, {String? batchNumber, int? units}) =>
      addScannedToBill(ref, stock, batchNumber: batchNumber, requestedUnits: units);

  Future<ScanFeedback> _handleCode(String raw, {bool toCounter = true}) =>
      handleScannedCode(context, ref, raw, toCounter: toCounter);

  Future<void> _openSmartScan() => openSmartScanner(context, ref);

  /// Every way to scan from this device in one place (F3).
  Future<void> _openScanHub() => showDialog<void>(
        context: context,
        builder: (_) => _ScanHub(
          onCode: (raw) => _handleCode(raw, toCounter: false),
          onSmartScan: DeviceFeatures.cameraScanning ? _openSmartScan : null,
          stationName: () => _station?.name,
          onToggleStation: DeviceFeatures.isPhone ? null : _toggleStation,
        ),
      );

  // ------------------------------------------------- this device as a counter

  Future<void> _toggleStation() async {
    if (_station != null) {
      _stopStation();
      unawaited(CounterMemory.setOff(true));
      return;
    }
    final name = await _askCounterName();
    if (name == null || !mounted) return;
    await _startStation(id: (await CounterMemory.load())?.$1, name: name);
  }

  Future<void> _startStation({String? id, required String name, bool quiet = false}) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null) return;
    final station = ScanStation(
      id: id ?? repo.newId(),
      storeId: repo.storeId,
      name: name,
      active: true,
      uid: repo.actor.uid,
      updatedAt: DateTime.now(),
    );
    try {
      await repo.saveStation(station);
    } catch (e) {
      if (mounted && !quiet) showMessage(context, friendlyError(e), error: true);
      return;
    }
    unawaited(CounterMemory.save(station.id, station.name));
    if (!mounted) return;
    setState(() => _station = station);
    _stationRepo = repo;
    _listenForScans(repo, station.id);
    // Keep the counter listed on phones while it stays open.
    _heartbeat = Timer.periodic(const Duration(hours: 1), (_) {
      final s = _station;
      if (s != null) {
        unawaited(repo
            .saveStation(ScanStation(
                id: s.id, storeId: s.storeId, name: s.name, active: true, uid: s.uid, updatedAt: DateTime.now()))
            .catchError((_) {})); // no internet just now: the next hour's will do
      }
    });
    if (!quiet) showMessage(context, 'Phones can now send scans to "$name".');
  }

  /// Follows the scans sent here; if that stops, says so and starts again.
  void _listenForScans(PharmacyRepository repo, String stationId) {
    _scanSub = repo.watchScansFor(stationId).listen((events) {
      if (_linkLost && mounted) setState(() => _linkLost = false);
      _onRemoteScans(events);
    }, onError: (Object _) {
      unawaited(_scanSub?.cancel());
      _scanSub = null;
      if (!mounted) return;
      setState(() => _linkLost = true);
      _relisten?.cancel();
      _relisten = Timer(const Duration(seconds: 20), () {
        if (mounted && _station?.id == stationId) _listenForScans(repo, stationId);
      });
    });
  }

  void _stopStation({bool notify = true}) {
    final station = _station;
    unawaited(_scanSub?.cancel());
    _heartbeat?.cancel();
    _relisten?.cancel();
    _linkLost = false;
    _scanSub = null;
    _heartbeat = null;
    if (station == null) return;
    _station = null;
    // Read from the field saved when the station started, not from `ref` —
    // this runs from dispose() too, where the widget's ref is already gone.
    final repo = _stationRepo;
    _stationRepo = null;
    if (repo != null) {
      unawaited(repo
          .saveStation(ScanStation(
              id: station.id,
              storeId: station.storeId,
              name: station.name,
              active: false,
              uid: station.uid,
              updatedAt: DateTime.now()))
          .catchError((_) {}));
    }
    if (notify && mounted) setState(() {});
  }

  Future<String?> _askCounterName() => showDialog<String>(context: context, builder: (_) => const _CounterNameDialog());

  /// Firestore pushes a new scan event the instant the phone sends one —
  /// this fires within a moment of that, for every scan, every time. Each
  /// one gets its own animated card (several in a row stack, not drop).
  ///
  /// While a bill is being saved, or before the stock has loaded, scans wait:
  /// they would be wiped with the saved bill or called unknown.
  void _onRemoteScans(List<ScanEvent> events) {
    if (!mounted) return;
    _latestScans = events;
    final now = DateTime.now();
    bool isNew(ScanEvent e) =>
        e.status == ScanEventStatus.pending &&
        !_handledScans.contains(e.id) &&
        (_waitingScans.contains(e.id) || now.difference(e.scannedAt).inMinutes.abs() < 10);
    final index = ref.read(stockIndexProvider).valueOrNull;
    if (_saving || index == null) {
      _waitingScans.addAll([for (final e in events) if (isNew(e)) e.id]);
      return;
    }

    // A scan we already applied was undone on the sender within its
    // 3-second window — reverse exactly what it added, even if that
    // happens after it was already on the bill.
    for (final e in events) {
      if (!e.cancelled) continue;
      if (_billedScans.remove(e.id)) {
        _showIncoming('${e.id}-undo', '${e.createdByName} (${e.deviceLabel})', 'Undo came too late: already on the saved bill', false);
      }
      final applied = _appliedByEvent.remove(e.id);
      if (applied == null) continue;
      applied.forEach(ref.read(cartProvider.notifier).removeUnits);
      unawaited(HapticFeedback.lightImpact());
      _showIncoming('${e.id}-undo', '${e.createdByName} (${e.deviceLabel})', 'Undone', true);
    }

    final pending = events.where(isNew).toList()..sort((a, b) => a.scannedAt.compareTo(b.scannedAt));
    _waitingScans.clear();
    final repo = ref.read(repositoryProvider);
    for (final e in pending) {
      _handledScans.add(e.id);
      final stock = (e.medicineId == null ? null : index[e.medicineId]) ?? resolveBarcode(e.rawBarcode, index).stock;
      final feedback = stock == null
          ? ScanFeedback('Unknown barcode ${e.rawBarcode}', ok: false)
          : _addScanned(stock, batchNumber: e.batchNumber, units: e.units);
      if (feedback.applied.isNotEmpty) _appliedByEvent[e.id] = feedback.applied;
      if (repo != null) unawaited(repo.markScanDone(e.id).catchError((_) {}));
      unawaited(feedback.ok ? HapticFeedback.mediumImpact() : HapticFeedback.heavyImpact());
      _showIncoming(e.id, '${e.createdByName} (${e.deviceLabel})', feedback.message, feedback.ok);
    }
  }

  void _showIncoming(String id, String from, String message, bool ok) {
    final toast = _IncomingScan(id: id, from: from, message: message, ok: ok);
    setState(() => _incoming.insert(0, toast));
    _incomingTimers[id] = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      setState(() => toast.leaving = true);
      _incomingTimers[id] = Timer(_IncomingScanCard.duration, () {
        if (!mounted) return;
        setState(() => _incoming.remove(toast));
        _incomingTimers.remove(id);
      });
    });
  }

  /// Takes the saved bill off the counter; what was scanned meanwhile stays
  /// as the start of the next one, and is pointed out.
  void _finishBill(CartState saved) {
    final kept = ref.read(cartProvider.notifier).finish(saved);
    _billedScans.addAll(_appliedByEvent.keys);
    _appliedByEvent.clear();
    if (kept > 0 && mounted) {
      showMessage(context, 'Scanned while saving, so not on that bill: $kept medicine${kept == 1 ? '' : 's'} on a new bill.');
    }
  }

  /// A bill is being completed: phone scans wait until it is saved.
  bool _saving = false;

  void _doneSaving() {
    _saving = false;
    if (mounted && _waitingScans.isNotEmpty) _onRemoteScans(_latestScans);
  }

  String get _query => _search.text.trim();

  List<StockSummary> _results(Map<String, StockSummary> index) {
    final q = _query.toLowerCase();
    if (q.isEmpty) return const [];
    final matches = index.values.where((s) {
      final m = s.medicine;
      return m.name.toLowerCase().contains(q) ||
          m.genericName.toLowerCase().contains(q) ||
          m.manufacturer.toLowerCase().contains(q) ||
          (m.barcode != null && m.barcode == _query);
    }).toList()
      ..sort((a, b) {
        if (a.isOutOfStock != b.isOutOfStock) return a.isOutOfStock ? 1 : -1;
        final aStarts = a.medicine.name.toLowerCase().startsWith(q);
        final bStarts = b.medicine.name.toLowerCase().startsWith(q);
        if (aStarts != bStarts) return aStarts ? -1 : 1;
        return a.medicine.name.toLowerCase().compareTo(b.medicine.name.toLowerCase());
      });
    return matches.take(40).toList();
  }

  /// Enter in the search box: a scanned barcode (EAN or GS1 DataMatrix) adds
  /// its medicine directly; otherwise the top match is picked.
  Future<void> _onSearchSubmitted(Map<String, StockSummary> index) async {
    if (_query.isEmpty) return;
    // USB/Bluetooth scanners type the code and press Enter: add one pack.
    if (Gs1Parser.parse(_query).gtin != null) {
      // A counter's own scanner always bills here.
      final feedback = await _handleCode(_query, toCounter: false);
      if (!mounted) return;
      _search.clear();
      setState(() {});
      showMessage(context, feedback.message, error: !feedback.ok);
      if (feedback.onAction != null && !feedback.ok) feedback.onAction!();
      _searchFocus.requestFocus();
      return;
    }
    final results = _results(index);
    if (results.isNotEmpty) {
      _pick(results.first);
    } else {
      showMessage(context, 'No medicine matches "$_query".');
    }
  }

  Future<void> _pick(StockSummary stock) async {
    if (!stock.medicine.scheduleType.isSellable) {
      showMessage(context, '${stock.medicine.name} is unclassified. A pharmacist must set its schedule in Stock first.',
          error: true);
      return;
    }
    final cart = ref.read(cartProvider);
    // While editing a bill, units it already holds are not "taken" from stock.
    final inBill = stock.sellableBatches
        .fold<int>(0, (sum, b) => sum + (cart.unitsByBatch[b.id] ?? 0) - cart.heldOf(b.id));
    if (stock.sellableUnits - inBill <= 0) {
      showMessage(context, stock.isOutOfStock ? '${stock.medicine.name} is out of stock.' : 'All available stock is already on this bill.',
          error: true);
      return;
    }
    final units = await showQuantityDialog(context, stock: stock, alreadyInBill: inBill);
    if (units == null || !mounted) return;
    try {
      ref.read(cartProvider.notifier).addMedicine(stock.medicine, stock.batches, units);
      _search.clear();
      setState(() {});
      _searchFocus.requestFocus();
    } catch (e) {
      showMessage(context, friendlyError(e), error: true);
    }
  }

  Future<void> _addReturn() async {
    if (ref.read(cartProvider).paymentMode == PaymentMode.credit) {
      showMessage(context, 'An udhaar bill cannot take a return here: use Returns.', error: true);
      return;
    }
    final choice = await showMedicineReturnDialog(context, onBill: true);
    if (choice != null) ref.read(cartProvider.notifier).addReturn(choice.line);
  }

  /// [sheetContext] is the phone checkout sheet, closed once the sale is saved.
  Future<void> _checkout({BuildContext? sheetContext}) async {
    // Also while the prescription is being filled in: F9 there must not
    // start a second one.
    if (_checkingOut || _saving) return;
    _saving = true;
    try {
      await _completeBill(sheetContext);
    } finally {
      _doneSaving();
    }
  }

  Future<void> _completeBill(BuildContext? sheetContext) async {
    final cart = ref.read(cartProvider);
    if (!cart.hasAnything) {
      showMessage(context, 'Add a medicine to the bill first.');
      return;
    }
    if (cart.returns.isNotEmpty && cart.paymentMode == PaymentMode.credit) {
      showMessage(context, 'An udhaar bill cannot take a return here: use Returns.', error: true);
      return;
    }
    // Money for medicines handed back goes the way this bill is paid.
    final refundMode = cart.paymentMode == PaymentMode.upi ? RefundMode.upi : RefundMode.cash;
    if (cart.isEmpty) {
      // Only medicines handed back, nothing bought.
      setState(() => _checkingOut = true);
      try {
        final done = await ref.read(repositoryProvider)!.returnMedicines(
              lines: cart.returns,
              refundMode: refundMode,
              customerName: cart.customerName,
            );
        _finishBill(cart);
        if (sheetContext != null && sheetContext.mounted) Navigator.of(sheetContext).pop();
        if (mounted) {
          showMessage(context, 'Returned. Give back ${formatRupees(done.refundPaise)} (${done.refundMode.label}). Stock updated.');
        }
      } catch (e) {
        if (mounted) showMessage(context, friendlyError(e), error: true);
      } finally {
        if (mounted) setState(() => _checkingOut = false);
      }
      return;
    }
    if (ScheduleCompliance.hasUnclassified(cart.schedules)) {
      showMessage(context, 'This bill has an unclassified medicine. Set its schedule in Stock before selling.',
          error: true);
      return;
    }
    if (cart.paymentMode == PaymentMode.split && (cart.cashPaise <= 0 || cart.upiPaise <= 0)) {
      showMessage(context, 'Cash + UPI: type the cash received (less than the bill). The rest is UPI.', error: true);
      return;
    }
    final editing = cart.editing;
    PrescriptionRecord? prescription;
    if (ScheduleCompliance.requiresPrescriptionRecord(cart.schedules)) {
      final before = editing?.prescription;
      prescription = await showPrescriptionDialog(
        context,
        patientName: before?.patientName ?? cart.customerName,
        patientPhone: before?.patientPhone ?? cart.customerPhone,
        doctorName: before?.doctorName ?? '',
        doctorRegistrationNumber: before?.doctorRegistrationNumber ?? '',
      );
      if (prescription == null || !mounted) return;
    }

    setState(() => _checkingOut = true);
    try {
      final repo = ref.read(repositoryProvider)!;
      final request = cart.toRequest(prescription: prescription);
      final sale = editing == null ? await repo.checkout(request) : await repo.editSale(editing.id, request);
      // Medicines handed back on this bill: back to stock, off the bill.
      String? returnFailed;
      if (editing == null && cart.returns.isNotEmpty) {
        try {
          await repo.returnMedicines(
            lines: cart.returns,
            refundMode: refundMode,
            saleId: sale.id,
            invoiceNumber: sale.invoiceNumber,
            customerName: sale.customerName,
          );
        } catch (e) {
          returnFailed = friendlyError(e);
        }
      }
      _finishBill(cart);
      _doneSaving(); // the bill shown next may stay open: scans go on
      if (returnFailed != null && mounted) {
        showMessage(context, 'Bill saved, but the return was not: $returnFailed Take it from Returns.', error: true);
      }
      if (!mounted) return;
      if (sheetContext != null && sheetContext.mounted) Navigator.of(sheetContext).pop();
      if (editing != null) {
        // Back to the bill, now showing the corrected copy.
        Navigator.of(context).pop(sale);
        return;
      }
      await showInvoice(context, sale, justCompleted: true);
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _checkingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stockAsync = ref.watch(stockIndexProvider);
    final wide = context.isWide;

    final body = AsyncBody<Map<String, StockSummary>>(
      value: stockAsync,
      builder: (index) {
        final searchField = _SearchField(
          controller: _search,
          focusNode: _searchFocus,
          onChanged: (_) => setState(() {}),
          onSubmitted: () => _onSearchSubmitted(index),
        );
        final results = _results(index);
        final main = _query.isEmpty
            ? _CartList(index: index)
            : _SearchResults(results: results, onPick: _pick, query: _query);

        if (wide) {
          return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Column(children: [
                Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.s), child: searchField),
                Expanded(child: main),
              ]),
            ),
            const VerticalDivider(width: 1),
            SizedBox(
              width: 360,
              child: _CheckoutPanel(onCheckout: _checkout, busy: _checkingOut),
            ),
          ]);
        }
        return Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(Space.m, Space.m, Space.m, Space.s), child: searchField),
          Expanded(child: main),
          _PhoneCheckoutBar(onOpen: () => _openCheckoutSheet(), busy: _checkingOut),
        ]);
      },
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f2): () => _searchFocus.requestFocus(),
        if (!widget.editMode) const SingleActivator(LogicalKeyboardKey.f3): _openScanHub,
        const SingleActivator(LogicalKeyboardKey.f9): _checkout,
        const SingleActivator(LogicalKeyboardKey.escape): () => setState(_search.clear),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: Text(widget.editMode
                ? 'Edit bill ${ref.watch(cartProvider.select((c) => c.editing?.invoiceNumber)) ?? ''}'
                : 'Billing'),
            bottom: widget.editMode
                ? PreferredSize(
                    preferredSize: const Size.fromHeight(32),
                    child: Container(
                      height: 32,
                      color: AppColors.primaryContainer,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: Space.l),
                      child: const Text('Change, add or remove medicines, then Save changes. Same bill number.',
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  )
                : _station == null
                ? null
                : PreferredSize(
                    preferredSize: const Size.fromHeight(32),
                    child: Container(
                      height: 32,
                      color: AppColors.primaryContainer,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: Space.l),
                      child: Text(
                          _linkLost
                              ? 'Phone scans are not coming in. Trying again…'
                              : 'Receiving phone scans as "${_station!.name}"',
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
            actions: widget.editMode ? null : [
              if (DeviceFeatures.isPhone)
                IconButton(tooltip: 'Smart Scan', icon: const Icon(PhosphorIconsBold.scanSmiley), onPressed: _openSmartScan)
              else
                wide
                    ? Padding(
                        padding: const EdgeInsets.only(right: Space.s),
                        child: FilledButton.tonalIcon(
                          onPressed: _openScanHub,
                          icon: const Icon(PhosphorIconsBold.scanSmiley),
                          label: const Text('Scan (F3)'),
                        ),
                      )
                    : IconButton(tooltip: 'Scan (F3)', icon: const Icon(PhosphorIconsBold.scanSmiley), onPressed: _openScanHub),
              if (DeviceFeatures.isPhone &&
                  !ref.watch(cartProvider.select((c) => c.isEmpty)) &&
                  (ref.watch(stationsProvider).valueOrNull ?? const <ScanStation>[])
                      .any((s) => s.isAvailableAt(DateTime.now())))
                IconButton(
                  tooltip: 'Send this bill to a counter',
                  icon: const Icon(PhosphorIconsBold.desktop),
                  onPressed: () => sendCartToStation(context, ref),
                ),
              // A customer hands medicine back while buying: it comes off this bill.
              if (ref.watch(currentUserProvider)?.role.canCancelSales ?? false)
                wide
                    ? TextButton.icon(
                        key: const ValueKey('bill-return'),
                        onPressed: _addReturn,
                        icon: const Icon(PhosphorIconsBold.arrowUUpLeft),
                        label: const Text('Return medicine'),
                      )
                    : IconButton(
                        key: const ValueKey('bill-return'),
                        tooltip: 'Return medicine',
                        icon: const Icon(PhosphorIconsBold.arrowUUpLeft),
                        onPressed: _addReturn,
                      ),
              if (ref.watch(cartProvider.select((c) => c.hasAnything)))
                TextButton.icon(
                  onPressed: () async {
                    if (await confirmDialog(context, title: 'Clear this bill?', message: 'All lines will be removed.', confirmLabel: 'Clear')) {
                      ref.read(cartProvider.notifier).clear();
                      _appliedByEvent.clear();
                    }
                  },
                  icon: const Icon(PhosphorIconsBold.trashSimple),
                  label: const Text('Clear'),
                ),
              if (wide)
                const Padding(
                  padding: EdgeInsets.only(right: Space.l),
                  child: Center(child: Text('F2 search · F9 complete', style: TextStyle(color: AppColors.muted))),
                ),
            ],
          ),
          body: Stack(children: [
            body,
            if (_incoming.isNotEmpty)
              Positioned(
                top: Space.m,
                right: Space.m,
                left: wide ? null : Space.m,
                child: IgnorePointer(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [for (final t in _incoming) _IncomingScanCard(key: ValueKey(t.id), scan: t)],
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  void _openCheckoutSheet() {
    // The sheet is its own route: it must see this screen's cart (a bill
    // being edited has a cart of its own).
    final container = ProviderScope.containerOf(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => UncontrolledProviderScope(
        container: container,
        child: FractionallySizedBox(
          heightFactor: 0.9,
          child: _CheckoutPanel(onCheckout: () => _checkout(sheetContext: context), busy: _checkingOut),
        ),
      ),
    );
  }
}

IconData _paymentIcon(PaymentMode mode) => switch (mode) {
      PaymentMode.cash => PhosphorIconsBold.money,
      PaymentMode.upi => PhosphorIconsBold.qrCode,
      PaymentMode.split => PhosphorIconsBold.arrowsSplit,
      PaymentMode.card => PhosphorIconsBold.creditCard,
      PaymentMode.credit => PhosphorIconsBold.notebook,
    };

/// Opens [sale] for correcting, on a cart of its own (a bill half-made at
/// the counter is left alone). Returns the corrected bill once saved.
Future<SaleInvoice?> openBillEditor(BuildContext context, WidgetRef ref, SaleInvoice sale) async {
  final refusal = SaleEdit.refusal(sale);
  if (refusal != null) {
    showMessage(context, refusal, error: true);
    return null;
  }
  final medicines = {
    for (final s in (ref.read(stockIndexProvider).valueOrNull ?? const <String, StockSummary>{}).values)
      s.medicine.id: s.medicine,
  };
  // An udhaar bill must open with its account, or saving it would quietly
  // turn it into a cash bill.
  CustomerCredit? customer;
  if (sale.customerId != null) {
    final all = await ref
        .read(customersProvider.future)
        .timeout(const Duration(seconds: 8), onTimeout: () => const <CustomerCredit>[]);
    customer = all.where((c) => c.id == sale.customerId).firstOrNull;
    if (!context.mounted) return null;
    if (customer == null) {
      showMessage(context, 'The udhaar account of this bill could not be loaded. Check the internet and try again.',
          error: true);
      return null;
    }
  }
  return Navigator.of(context).push<SaleInvoice>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => ProviderScope(
      overrides: [
        cartProvider.overrideWith((ref) => CartNotifier()..loadForEdit(sale, medicines: medicines, creditCustomer: customer)),
      ],
      child: const BillingScreen(editMode: true),
    ),
  ));
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.focusNode, required this.onChanged, required this.onSubmitted});

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: context.isWide,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search medicine, generic or scan barcode',
        prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(PhosphorIconsBold.x),
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              ),
      ),
      onChanged: onChanged,
      onSubmitted: (_) => onSubmitted(),
    );
  }
}

class _SearchResults extends StatelessWidget {
  const _SearchResults({required this.results, required this.onPick, required this.query});
  final List<StockSummary> results;
  final ValueChanged<StockSummary> onPick;
  final String query;

  @override
  Widget build(BuildContext context) {
    if (results.isEmpty) {
      return EmptyState(
        icon: PhosphorIconsBold.magnifyingGlassMinus,
        title: 'No medicine matches "$query"',
        message: 'Owners and pharmacists can add new medicines from Purchases.',
      );
    }
    final text = Theme.of(context).textTheme;
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: Space.l),
      itemCount: results.length,
      separatorBuilder: (_, _) => const Divider(indent: Space.l, endIndent: Space.l),
      itemBuilder: (context, i) {
        final s = results[i];
        final next = s.nextBatch;
        return FadeSlideIn(index: i, child: ListTile(
          onTap: () => onPick(s),
          leading: MedicineIcon(name: s.medicine.name, packLabel: s.medicine.packSizeLabel),
          title: Row(children: [
            Flexible(child: Text(s.medicine.name, maxLines: 2, overflow: TextOverflow.ellipsis)),
            const SizedBox(width: Space.s),
            ScheduleBadge(s.medicine.scheduleType),
          ]),
          subtitle: Text('${s.medicine.genericName} · ${s.medicine.packSizeLabel}',
              maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 130),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(next == null ? '—' : formatRupees(next.mrpPaise), style: text.titleSmall),
              Text(
                s.isOutOfStock ? 'Out of stock' : PackUnits.describeFor(s.sellableUnits, s.medicine.unitsPerPack, s.medicine.packSizeLabel),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall?.copyWith(color: s.isOutOfStock ? AppColors.danger : AppColors.muted),
              ),
            ]),
          ),
        ));
      },
    );
  }
}

class _CartList extends ConsumerWidget {
  const _CartList({required this.index});
  final Map<String, StockSummary> index;

  static Future<void> _editPrice(BuildContext context, WidgetRef ref, int i, CartLine line) async {
    final choice = await showLinePriceDialog(context, line);
    if (choice != null) ref.read(cartProvider.notifier).setLineRate(i, choice.ratePaise);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    if (!cart.hasAnything) {
      return EmptyState(
        icon: PhosphorIconsBold.basket,
        title: 'New bill',
        message: DeviceFeatures.isPhone
            ? 'Search or scan a medicine to start.'
            : 'Search a medicine, or press F3 to scan.',
      );
    }
    final text = Theme.of(context).textTheme;
    final batchById = {for (final s in index.values) for (final b in s.batches) b.id: b};
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.l),
      itemCount: cart.lines.length + cart.returns.length,
      separatorBuilder: (_, _) => const SizedBox(height: Space.s),
      itemBuilder: (context, i) {
        if (i >= cart.lines.length) {
          final r = i - cart.lines.length;
          return FadeSlideIn(
            key: ValueKey('cart-return-$r'),
            child: _ReturnRow(line: cart.returns[r], onRemove: () => ref.read(cartProvider.notifier).removeReturn(r)),
          );
        }
        final line = cart.lines[i];
        final batch = batchById[line.batchId];
        // While editing a bill, what that bill already holds counts as available.
        final available = (batch?.quantity ?? 0) + cart.heldOf(line.batchId);
        final short = line.quantity > available;
        final step = line.unitsPerPack > 1 ? line.unitsPerPack : 1;
        final stock = index[line.medicineId];
        final card = Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.xs, Space.s),
            child: Row(children: [
              MedicineIcon(name: line.name, packLabel: stock?.medicine.packSizeLabel ?? '', size: 32),
              const SizedBox(width: Space.m),
              // The name has the whole top line beside the price: on a phone its
              // strength ("100mg") must never be cut off.
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: DoubleClickArea(
                        onDoubleClick: () => _editPrice(context, ref, i, line),
                        child: Row(children: [
                          Flexible(child: Text(line.name, style: text.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis)),
                          const SizedBox(width: Space.s),
                          ScheduleBadge(line.scheduleType),
                        ]),
                      ),
                    ),
                    const SizedBox(width: Space.s),
                    Tooltip(
                      message: 'Change price (sell below MRP)',
                      child: InkWell(
                        key: ValueKey('price-$i'),
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => _editPrice(context, ref, i, line),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: 2),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            if (line.isDiscounted) ...[
                              Text(formatRupees(line.mrpLinePaise),
                                  style: text.bodySmall?.copyWith(
                                      color: AppColors.muted, decoration: TextDecoration.lineThrough)),
                              const SizedBox(width: Space.xs),
                            ],
                            Text(formatRupees(line.lineTotalPaise),
                                style: text.titleSmall?.copyWith(color: line.isDiscounted ? AppColors.accent : null)),
                            const SizedBox(width: 2),
                            const Icon(PhosphorIconsBold.pencilSimple, size: 14, color: AppColors.muted),
                          ]),
                        ),
                      ),
                    ),
                  ]),
                  Row(children: [
                    Expanded(
                      child: DoubleClickArea(
                        onDoubleClick: () => _editPrice(context, ref, i, line),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(
                            'Batch ${line.batchNumber} · Exp ${DateFormat('MM/yy').format(line.expiryDate)} · '
                            '${formatRupees(line.mrpPaise)}${line.unitsPerPack > 1 ? '/${line.unitsPerPack}' : ''}',
                            style: text.bodySmall?.copyWith(color: AppColors.muted),
                            maxLines: 2,
                          ),
                          if (short)
                            Text(available == 0 ? 'This batch just ran out — remove the line.' : 'Only $available left in this batch.',
                                style: text.bodySmall?.copyWith(color: AppColors.danger)),
                        ]),
                      ),
                    ),
                    const SizedBox(width: Space.s),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      // One quiet pill: − quantity +, Apple-style.
                      Container(
                        height: 34,
                        decoration: BoxDecoration(
                          color: AppColors.scaffold,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          _StepButton(
                            tooltip: step > 1 ? 'One pack less' : 'One less',
                            icon: PhosphorIconsBold.minus,
                            onPressed: () =>
                                ref.read(cartProvider.notifier).setQuantity(i, line.quantity - step, available: available),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: stock == null
                                ? null
                                : () async {
                                    // Editing one line: cap at what this line's batch holds.
                                    final units = await showQuantityDialog(context,
                                        stock: stock,
                                        alreadyInBill: stock.sellableUnits - available,
                                        initialUnits: line.quantity,
                                        batchNumber: line.batchNumber);
                                    if (units != null) {
                                      final ok = ref.read(cartProvider.notifier).setQuantity(i, units, available: available);
                                      if (!ok && context.mounted) {
                                        showMessage(context, 'Batch ${line.batchNumber} has only $available.', error: true);
                                      }
                                    }
                                  },
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minWidth: 36),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs),
                                child: RollingText(
                                  line.unitsPerPack > 1
                                      ? PackUnits.describeFor(line.quantity, line.unitsPerPack, stock?.medicine.packSizeLabel ?? '')
                                      : '${line.quantity}',
                                  textAlign: TextAlign.center,
                                  style: text.titleSmall,
                                ),
                              ),
                            ),
                          ),
                          _StepButton(
                            tooltip: step > 1 ? 'One pack more' : 'One more',
                            icon: PhosphorIconsBold.plus,
                            onPressed: () {
                              final ok =
                                  ref.read(cartProvider.notifier).setQuantity(i, line.quantity + step, available: available);
                              if (!ok) showMessage(context, 'Batch ${line.batchNumber} has only $available.', error: true);
                            },
                          ),
                        ]),
                      ),
                      const SizedBox(width: Space.xs),
                      IconButton(
                        tooltip: 'Remove line',
                        visualDensity: VisualDensity.compact,
                        style: quietDelete,
                        icon: const Icon(PhosphorIconsBold.trashSimple, size: 20),
                        onPressed: () => ref.read(cartProvider.notifier).remove(i),
                      ),
                    ]),
                  ]),
                ]),
              ),
            ]),
          ),
        );
        // Double-click the name (PC) or long-press the line (phone) to change its price.
        return _CartRowAnimator(
          key: ValueKey(line.batchId),
          quantity: line.quantity,
          child: GestureDetector(
            onLongPress: () => _editPrice(context, ref, i, line),
            child: card,
          ),
        );
      },
    );
  }
}

/// Wraps one bill line so it flies in the first time it appears (new key =
/// a fresh State, so this naturally only fires once) and pulses once
/// whenever its quantity changes after that — the only cue a counter has
/// that a phone's scan just landed, without having to stare at the list.
class _CartRowAnimator extends StatefulWidget {
  const _CartRowAnimator({super.key, required this.quantity, required this.child});
  final int quantity;
  final Widget child;

  @override
  State<_CartRowAnimator> createState() => _CartRowAnimatorState();
}

class _CartRowAnimatorState extends State<_CartRowAnimator> with TickerProviderStateMixin {
  late final _entrance = AnimationController(vsync: this, duration: const Duration(milliseconds: 280))..forward();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) _entrance.value = 1;
  }
  late final _enterCurve = CurvedAnimation(parent: _entrance, curve: Curves.easeOutCubic);
  late final _pulseController = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
  late final _pulse = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 1),
  ]).animate(CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut));

  @override
  void didUpdateWidget(_CartRowAnimator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.quantity != oldWidget.quantity && !reduceMotion(context)) _pulseController.forward(from: 0);
  }

  @override
  void dispose() {
    _entrance.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_enterCurve, _pulse]),
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: _enterCurve.value,
        child: Transform.translate(
          offset: Offset((1 - _enterCurve.value) * 24, 0),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: Color.lerp(Colors.transparent, AppColors.accent.withValues(alpha: 0.18), _pulse.value),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _PhoneCheckoutBar extends ConsumerWidget {
  const _PhoneCheckoutBar({required this.onOpen, required this.busy});
  final VoidCallback onOpen;
  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    final summary = cart.summary;
    final text = Theme.of(context).textTheme;
    // A hairline and a soft shadow above, not a heavy band.
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: const Border(top: BorderSide(color: AppColors.border)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 16, offset: const Offset(0, -4))],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s),
        child: Row(children: [
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (cart.toPayPaise >= 0)
                CountUpAmount(cart.toPayPaise, style: text.titleLarge)
              else
                Text('Give back ${formatRupees(-cart.toPayPaise)}', style: text.titleLarge?.copyWith(color: AppColors.danger)),
              Text(
                  '${cart.lines.length} line${cart.lines.length == 1 ? '' : 's'}'
                  '${cart.returns.isEmpty ? '' : ' · ${cart.returns.length} returned'}'
                  ' · incl. GST ${formatRupees(summary.gstPaise)}',
                  style: text.bodySmall?.copyWith(color: AppColors.muted)),
            ]),
          ),
          FilledButton(
            onPressed: !cart.hasAnything || busy ? null : onOpen,
            child: const Text('Checkout'),
          ),
        ]),
      ),
    );
  }
}

class _CheckoutPanel extends ConsumerStatefulWidget {
  const _CheckoutPanel({required this.onCheckout, required this.busy});
  final Future<void> Function() onCheckout;
  final bool busy;

  @override
  ConsumerState<_CheckoutPanel> createState() => _CheckoutPanelState();
}

class _CheckoutPanelState extends ConsumerState<_CheckoutPanel> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _cash;
  bool _localBusy = false;

  @override
  void initState() {
    super.initState();
    final cart = ref.read(cartProvider);
    _name = TextEditingController(text: cart.customerName);
    _phone = TextEditingController(text: cart.customerPhone);
    _cash = TextEditingController(text: cart.cashPaise > 0 ? _rupeesText(cart.cashPaise) : '');
  }

  static String _rupeesText(int paise) =>
      paise % 100 == 0 ? '${paise ~/ 100}' : (paise / 100).toStringAsFixed(2);

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _cash.dispose();
    super.dispose();
  }

  Future<void> _complete() async {
    setState(() => _localBusy = true);
    try {
      await widget.onCheckout();
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final notifier = ref.read(cartProvider.notifier);
    final summary = cart.summary;
    final text = Theme.of(context).textTheme;
    String rate(double r) => r == r.roundToDouble() ? r.toStringAsFixed(0) : r.toStringAsFixed(1);

    // Keep the fields in step when the cart is cleared or a credit customer chosen.
    if (_name.text != cart.customerName) _name.text = cart.customerName;
    if (_phone.text != cart.customerPhone) _phone.text = cart.customerPhone;
    if ((parseRupeesToPaise(_cash.text) ?? 0) != cart.cashPaise) {
      _cash.text = cart.cashPaise > 0 ? _rupeesText(cart.cashPaise) : '';
    }
    final udhaarEnabled = ref.watch(storeProvider).valueOrNull?.udhaarEnabled ?? false;
    final credit = udhaarEnabled && cart.paymentMode == PaymentMode.credit;
    final busy = widget.busy || _localBusy;

    return ListView(
      padding: const EdgeInsets.all(Space.l),
      children: [
        const SectionHeader('Customer', icon: PhosphorIconsBold.userCircle),
        if (credit)
          _CreditCustomerPicker(selected: cart.creditCustomer, onChanged: notifier.setCreditCustomer)
        else ...[
          TextField(
            controller: _name,
            decoration: const InputDecoration(
              labelText: 'Name (optional)',
              prefixIcon: Icon(PhosphorIconsBold.user, size: 18),
            ),
            textCapitalization: TextCapitalization.words,
            onChanged: (v) => notifier.setCustomer(name: v),
          ),
          const SizedBox(height: Space.s),
          TextField(
            controller: _phone,
            decoration: const InputDecoration(
              labelText: 'Mobile (WhatsApp bill)',
              prefixIcon: Icon(PhosphorIconsBold.whatsappLogo, size: 18),
            ),
            keyboardType: TextInputType.phone,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')), LengthLimitingTextInputFormatter(15)],
            onChanged: (v) => notifier.setCustomer(phone: v),
          ),
        ],
        const SizedBox(height: Space.l),
        const SectionHeader('Payment', icon: PhosphorIconsBold.wallet),
        Wrap(spacing: Space.s, runSpacing: Space.s, children: [
          for (final mode in PaymentMode.values.where((m) => udhaarEnabled || m != PaymentMode.credit))
            ChoiceChip(
              key: ValueKey('pay-${mode.name}'),
              showCheckmark: false,
              avatar: Icon(_paymentIcon(mode), size: 16),
              label: Text(mode == PaymentMode.credit ? 'Udhaar' : mode.label),
              selected: cart.paymentMode == mode,
              onSelected: (_) => notifier.setPaymentMode(mode),
            ),
        ]),
        if (cart.paymentMode == PaymentMode.split) ...[
          const SizedBox(height: Space.m),
          // Cash + UPI: type the cash; the rest of the bill is UPI.
          TextField(
            key: const ValueKey('split-cash'),
            controller: _cash,
            decoration: const InputDecoration(labelText: 'Cash received (₹)', prefixText: '₹ '),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,7}(\.\d{0,2})?'))],
            onChanged: (v) => notifier.setCashPart(parseRupeesToPaise(v) ?? 0),
          ),
          const SizedBox(height: Space.xs),
          Builder(builder: (context) {
            final ok = cart.cashPaise > 0 && cart.upiPaise > 0;
            return Text(
              cart.cashPaise <= 0
                  ? 'Type the cash part — the rest is UPI.'
                  : ok
                      ? 'UPI: ${formatRupees(cart.upiPaise)}'
                      : 'Cash is the whole bill — choose Cash instead.',
              key: const ValueKey('split-upi'),
              style: text.bodyMedium?.copyWith(
                  color: ok ? AppColors.accent : AppColors.warning, fontWeight: ok ? FontWeight.w600 : null),
            );
          }),
        ],
        const Divider(height: Space.xl * 1.5),
        AmountRow('MRP total', formatRupees(cart.mrpTotalPaise)),
        if (cart.mrpTotalPaise > cart.subtotalPaise)
          AmountRow('Lower prices', '−${formatRupees(cart.mrpTotalPaise - cart.subtotalPaise)}'),
        InkWell(
          key: const ValueKey('bill-discount-row'),
          borderRadius: BorderRadius.circular(6),
          onTap: cart.isEmpty
              ? null
              : () async {
                  final paise = await showBillDiscountDialog(context,
                      subtotalPaise: cart.subtotalPaise, currentPaise: cart.appliedBillDiscountPaise);
                  if (paise != null) notifier.setBillDiscount(paise);
                },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              Icon(PhosphorIconsBold.tag, size: 16, color: AppColors.accent),
              const SizedBox(width: Space.xs),
              Expanded(
                child: Text(cart.appliedBillDiscountPaise > 0 ? 'Discount' : 'Add discount',
                    style: text.bodyMedium?.copyWith(color: AppColors.accent)),
              ),
              Text(cart.appliedBillDiscountPaise > 0 ? '−${formatRupees(cart.appliedBillDiscountPaise)}' : '',
                  style: text.bodyMedium),
            ]),
          ),
        ),
        for (final slab in summary.slabs)
          AmountRow('GST ${rate(slab.rate)}% (on ${formatRupees(slab.taxablePaise)})', formatRupees(slab.gstPaise)),
        AmountRow('Taxable value', formatRupees(summary.taxablePaise)),
        AmountRow('Round off', formatRupees(summary.roundOffPaise)),
        const Divider(height: Space.l),
        if (cart.returns.isNotEmpty) ...[
          AmountRow('Bill', formatRupees(summary.payablePaise)),
          AmountRow('Returned medicines', '−${formatRupees(cart.returnPaise)}'),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(
              child: Text(cart.returns.isEmpty ? 'Payable' : (cart.toPayPaise >= 0 ? 'To pay' : 'Give back'),
                  style: text.titleMedium),
            ),
            const SizedBox(width: Space.s),
            CountUpAmount(cart.toPayPaise.abs(),
                key: const ValueKey('to-pay'),
                style: text.titleMedium?.copyWith(color: cart.toPayPaise < 0 ? AppColors.danger : null),
                textAlign: TextAlign.right),
          ]),
        ),
        const SizedBox(height: Space.l),
        FilledButton(
          onPressed: !cart.hasAnything || busy ? null : _complete,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          child: busy
              ? const ButtonSpinner()
              : Text(cart.editing != null ? 'Save changes' : (cart.isEmpty ? 'Complete return' : 'Complete sale')),
        ),
        if (ScheduleCompliance.requiresPrescriptionRecord(cart.schedules)) ...[
          const SizedBox(height: Space.s),
          Text('Schedule H1/X item on bill — you\'ll be asked for patient & doctor details.',
              style: text.bodySmall?.copyWith(color: AppColors.warning)),
        ],
      ],
    );
  }
}

/// Off by default (Settings → Udhaar accounts). Shown only once the owner
/// turns it on for this store.
class _CreditCustomerPicker extends ConsumerWidget {
  const _CreditCustomerPicker({required this.selected, required this.onChanged});
  final CustomerCredit? selected;
  final ValueChanged<CustomerCredit?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    if (selected != null) {
      final live = ref.watch(customersProvider).valueOrNull?.where((c) => c.id == selected!.id).firstOrNull ?? selected!;
      return Card(
        child: ListTile(
          title: Text(live.name, overflow: TextOverflow.ellipsis),
          subtitle: Text('${live.phoneNumber.isEmpty ? 'No phone' : live.phoneNumber} · ${live.outstandingBalancePaise < 0 ? 'advance' : 'owes'} ${formatRupees(live.outstandingBalancePaise.abs())}'
              '${live.creditLimitPaise > 0 ? ' of ${formatRupees(live.creditLimitPaise)} limit' : ''}'),
          trailing: IconButton(tooltip: 'Change customer', icon: const Icon(PhosphorIconsBold.x), onPressed: () => onChanged(null)),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Udhaar sales go on a customer account.', style: text.bodySmall?.copyWith(color: AppColors.muted)),
      const SizedBox(height: Space.s),
      OutlinedButton.icon(
        onPressed: () async {
          final customer = await pickCustomer(context);
          if (customer != null) onChanged(customer);
        },
        icon: const Icon(PhosphorIconsBold.userFocus),
        label: const Text('Choose customer'),
      ),
    ]);
  }
}

/// Owns its controller for its own real lifetime, not the dialog route's
/// pop future — that resolves before the exit transition finishes, which
/// disposed the controller while the (still-animating-out) field used it.
class _CounterNameDialog extends StatefulWidget {
  const _CounterNameDialog();

  @override
  State<_CounterNameDialog> createState() => _CounterNameDialogState();
}

class _CounterNameDialogState extends State<_CounterNameDialog> {
  late final _controller = TextEditingController(text: '${DeviceFeatures.label} counter');

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Receive scans from phones'),
      content: DialogBody(
        child: TextField(
          controller: _controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Counter name', helperText: 'Shown on the phone, e.g. "Counter 1"'),
          onSubmitted: (v) => Navigator.pop(context, v.trim().isEmpty ? null : v.trim()),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim().isEmpty ? null : _controller.text.trim()),
          child: const Text('Start'),
        ),
      ],
    );
  }
}

/// The scanner window: a USB scanner (or typing) works on every device;
/// Smart Scan and the phone link appear where the device has them.
class _ScanHub extends StatefulWidget {
  const _ScanHub({
    required this.onCode,
    required this.onSmartScan,
    required this.stationName,
    required this.onToggleStation,
  });

  final Future<ScanFeedback> Function(String raw) onCode;
  final Future<void> Function()? onSmartScan;
  final String? Function() stationName;
  final Future<void> Function()? onToggleStation;

  @override
  State<_ScanHub> createState() => _ScanHubState();
}

class _ScanHubState extends State<_ScanHub> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  ScanFeedback? _feedback;
  int _added = 0;

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final raw = _code.text.trim();
    if (raw.isEmpty) return;
    final feedback = await widget.onCode(raw);
    if (!mounted) return;
    setState(() {
      _feedback = feedback;
      if (feedback.ok) _added++;
      _code.clear();
    });
    _focus.requestFocus();
  }

  Future<void> _then(Future<void> Function() action) async {
    Navigator.of(context).pop();
    await action();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final feedback = _feedback;
    final station = widget.stationName();
    return AlertDialog(
      title: const Text('Scan medicine'),
      content: DialogBody(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _code,
            focusNode: _focus,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Barcode',
              hintText: 'Scan with the USB scanner, or type and press Enter',
              prefixIcon: Icon(PhosphorIconsBold.barcode),
            ),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: Space.s),
          if (feedback != null)
            Row(children: [
              Icon(feedback.ok ? PhosphorIconsBold.checkCircle : PhosphorIconsBold.warningCircle,
                  color: feedback.ok ? AppColors.accent : AppColors.danger, size: 20),
              const SizedBox(width: Space.s),
              Expanded(child: Text(feedback.message, style: text.bodyMedium)),
              if (feedback.onAction != null)
                TextButton(onPressed: feedback.onAction, child: Text(feedback.actionLabel ?? 'Fix')),
            ])
          else
            Text('Each scan adds one pack to the bill. Keep scanning — this window stays open.',
                style: text.bodySmall?.copyWith(color: AppColors.muted)),
          const Divider(height: Space.xl),
          if (widget.onSmartScan != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(PhosphorIconsBold.camera),
              title: const Text('Smart Scan'),
              subtitle: const Text('Point at a barcode to add it, or tap the camera button for a pack or a bill'),
              onTap: () => _then(widget.onSmartScan!),
            ),
          if (widget.onToggleStation != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(station == null ? PhosphorIconsBold.deviceMobile : PhosphorIconsBold.deviceMobileSlash),
              title: Text(station == null ? 'Use a phone as the scanner' : 'Stop receiving phone scans'),
              subtitle: Text(station == null
                  ? 'Scans made on the phone appear on this bill'
                  : 'Receiving as "$station"'),
              onTap: () => _then(widget.onToggleStation!),
            ),
        ]),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(_added == 0 ? 'Close' : 'Done · $_added added'),
        ),
      ],
    );
  }
}

/// A scan that just arrived wirelessly from a phone, shown on screen briefly.
class _IncomingScan {
  _IncomingScan({required this.id, required this.from, required this.message, required this.ok});
  final String id;
  final String from;
  final String message;
  final bool ok;
  bool leaving = false;
}

/// Slides in from the side the instant a phone's scan lands here, and fades
/// away a few seconds later — so every single scan, however many come in a
/// row, is seen arriving and being applied, not just logged silently.
class _IncomingScanCard extends StatelessWidget {
  const _IncomingScanCard({super.key, required this.scan});
  final _IncomingScan scan;

  static const duration = Duration(milliseconds: 240);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: scan.leaving ? 0 : 1),
        duration: reduceMotion(context) ? Duration.zero : duration,
        curve: Curves.easeOutCubic,
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(offset: Offset((1 - t) * 24, 0), child: child),
        ),
        child: Card(
          elevation: 4,
          color: scan.ok ? AppColors.primaryContainer : AppColors.dangerContainer,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s),
              child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(scan.ok ? PhosphorIconsBold.bellRinging : PhosphorIconsBold.warningCircle,
                    color: scan.ok ? AppColors.accent : AppColors.danger, size: 20),
                const SizedBox(width: Space.s),
                Flexible(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(scan.from, style: text.labelSmall?.copyWith(color: AppColors.muted)),
                    Text(scan.message, style: text.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// The − or + in a bill line's quantity pill.
class _StepButton extends StatelessWidget {
  const _StepButton({required this.tooltip, required this.icon, required this.onPressed});
  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
        padding: EdgeInsets.zero,
        iconSize: 16,
        color: AppColors.primary,
        icon: Icon(icon),
      );
}

/// A medicine handed back on this bill: shown under the lines sold, its
/// value taken off what the customer pays.
class _ReturnRow extends StatelessWidget {
  const _ReturnRow({required this.line, required this.onRemove});
  final ReturnLine line;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.xs, Space.s),
        child: Row(children: [
          const Icon(PhosphorIconsBold.arrowUUpLeft, size: 26, color: AppColors.warning),
          const SizedBox(width: Space.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(line.name, style: text.titleSmall, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: Space.s),
                const Pill('Return', foreground: AppColors.warning, background: AppColors.warningContainer),
              ]),
              Text('Batch ${line.batchNumber} · ${PackUnits.describe(line.quantity, line.unitsPerPack)} back to stock',
                  style: text.bodySmall?.copyWith(color: AppColors.muted), maxLines: 2),
            ]),
          ),
          Text('−${formatRupees(line.refundPaise)}', style: text.titleSmall?.copyWith(color: AppColors.danger)),
          IconButton(
            tooltip: 'Remove return',
            icon: const Icon(PhosphorIconsBold.x, size: 18),
            color: AppColors.muted,
            onPressed: onRemove,
          ),
        ]),
      ),
    );
  }
}
