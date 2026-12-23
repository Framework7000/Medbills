import '../models/purchase_record.dart';
import '../models/sale_invoice.dart';
import '../models/sale_return.dart';
import 'billing_calculator.dart';
import 'checkout_engine.dart';
import 'pack_units.dart';
import 'stock_receipt.dart';

/// The internet can drop after something was saved but before the answer is
/// back. The counter then sees an error and tries again, with the same record
/// id. These look at what is on record under that id already: the same thing
/// (then it is done), or something that was changed in between (then the
/// person is told what was saved, instead of saving it twice).
class SavedOnce {
  /// The sale [before] on record for a bill that is being completed again;
  /// null when it has to be saved. A cancelled one may be sold again.
  static SaleInvoice? sale(SaleInvoice? before) {
    if (before == null || (before.isCancelled && !before.isReplaced)) return null;
    if (before.isReplaced) {
      throw CheckoutException(['This bill was saved as ${before.invoiceNumber} and edited after that. Clear it here.']);
    }
    return before;
  }

  /// What to say when [now] is not what was received; null when it is.
  static String? receiptProblem(PurchaseRecord before, StockReceipt now) {
    final same = before.batchId == now.batchId &&
        before.quantity == now.totalUnits &&
        before.freeQuantity == now.freeUnits &&
        before.purchasePricePaise == now.purchasePricePaise &&
        before.mrpPaise == now.mrpPaise &&
        before.supplierName == now.distributorName &&
        before.supplierInvoiceNumber == now.supplierInvoiceNumber.trim();
    if (same) return null;
    return 'Already received before the internet dropped: ${before.medicineName}, batch ${before.batchNumber}, '
        '${PackUnits.describe(before.quantity, before.unitsPerPack)}. To change it, open it in Stock.';
  }

  /// The same for a return from a bill: [units] by line of the bill.
  static String? returnProblem(SaleReturn before, Map<int, int> units, RefundMode mode) {
    final asked = {for (final e in units.entries) if (e.value != 0) e.key: e.value};
    final saved = {for (final l in before.lines) l.lineIndex: l.quantity};
    final same = asked.length == saved.length && asked.entries.every((e) => saved[e.key] == e.value);
    return same && before.refundMode == mode ? null : _alreadyReturned(before);
  }

  /// The same for medicines returned without their bill.
  static String? looseReturnProblem(SaleReturn before, List<ReturnLine> lines, RefundMode mode) {
    String key(ReturnLine l) => '${l.batchId}/${l.quantity}/${l.refundPaise}';
    final saved = before.lines.map(key).toList()..sort();
    final asked = lines.map(key).toList()..sort();
    final same = saved.length == asked.length && Iterable<int>.generate(saved.length).every((i) => saved[i] == asked[i]);
    return same && before.refundMode == mode ? null : _alreadyReturned(before);
  }

  static String _alreadyReturned(SaleReturn r) => 'Already returned before the internet dropped: '
      '${r.lines.map((l) => l.name).toSet().join(', ')}, ${formatRupees(r.refundPaise)} back (${r.refundMode.label}).';
}
