import '../models/bill_scan.dart';
import '../models/medicine.dart';
import '../models/scan_link.dart';

/// How far something sent from the phone has come.
enum SentState {
  waiting('Waiting'),
  missed('Not picked up'),
  onBill('On the bill'),
  undone('Taken back'),
  toCheck('To be checked'),
  received('Received'),
  dropped('Not used');

  const SentState(this.label);
  final String label;
}

/// One medicine or supplier bill sent from the phone to the counter.
class SentItem {
  const SentItem({
    required this.id,
    required this.name,
    required this.at,
    required this.state,
    this.supplierBill = false,
  });

  final String id;
  final String name;
  final DateTime at;
  final SentState state;
  final bool supplierBill;

  /// A counter that is open takes a scan within seconds: after this long
  /// nobody will.
  static const missedAfter = Duration(minutes: 10);

  /// What a scan was of: the medicine, not the digits of its barcode.
  static String nameOf(ScanEvent scan, Iterable<Medicine> medicines) =>
      medicines.where((m) => m.id == scan.medicineId).firstOrNull?.name ??
      medicines.where((m) => (m.barcode ?? '').isNotEmpty && m.barcode == scan.rawBarcode).firstOrNull?.name ??
      scan.rawBarcode;

  /// What was sent on [now]'s day, the latest first.
  static List<SentItem> today({
    required Iterable<ScanEvent> scans,
    required Iterable<BillScan> bills,
    required Iterable<Medicine> medicines,
    required DateTime now,
  }) {
    bool isToday(DateTime t) => t.year == now.year && t.month == now.month && t.day == now.day;
    return [
      for (final s in scans.where((s) => isToday(s.scannedAt)))
        SentItem(
          id: s.id,
          name: nameOf(s, medicines),
          at: s.scannedAt,
          state: switch (s.status) {
            ScanEventStatus.done => SentState.onBill,
            ScanEventStatus.cancelled => SentState.undone,
            ScanEventStatus.pending => now.difference(s.scannedAt) > missedAfter ? SentState.missed : SentState.waiting,
          },
        ),
      for (final b in bills.where((b) => isToday(b.createdAt)))
        SentItem(
          id: b.id,
          name: b.draft.supplierName.isEmpty ? 'Supplier bill' : b.draft.supplierName,
          at: b.createdAt,
          supplierBill: true,
          state: switch (b.status) {
            BillScanStatus.draft => SentState.toCheck,
            BillScanStatus.received => SentState.received,
            BillScanStatus.discarded => SentState.dropped,
          },
        ),
    ]..sort((a, b) => b.at.compareTo(a.at));
  }
}
