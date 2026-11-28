import '../models/batch.dart';
import '../models/medicine.dart';
import '../models/sale_return.dart';
import 'billing_calculator.dart';

/// A medicine brought back without its bill (the customer does not know
/// when it was bought), or handed back while a new bill is being made.
/// The line is not tied to any earlier bill line ([ReturnLine.lineIndex] −1).
class LooseReturn {
  /// What [units] of [batch] are worth at MRP: the refund unless the
  /// pharmacist types a different amount.
  static int mrpValuePaise({required Medicine medicine, required Batch batch, required int units}) =>
      BillingCalculator.linePaise(mrpPaisePerPack: batch.mrpPaise, unitsPerPack: medicine.unitsPerPack, quantityUnits: units);

  static ReturnLine line({required Medicine medicine, required Batch batch, required int units, int? refundPaise}) =>
      ReturnLine(
        lineIndex: -1,
        medicineId: medicine.id,
        batchId: batch.id,
        name: medicine.name,
        batchNumber: batch.batchNumber,
        unitsPerPack: medicine.unitsPerPack,
        quantity: units,
        refundPaise: refundPaise ?? mrpValuePaise(medicine: medicine, batch: batch, units: units),
        costPaise: BillingCalculator.linePaise(
            mrpPaisePerPack: batch.purchasePricePaise, unitsPerPack: medicine.unitsPerPack, quantityUnits: units),
        gstRate: medicine.gstRate,
      );

  /// Why these lines cannot be taken back (empty: they can).
  static List<String> problems(List<ReturnLine> lines, RefundMode mode) => [
        if (lines.isEmpty) 'Choose a medicine to return.',
        if (mode == RefundMode.udhaar) 'A return without its bill is refunded in cash or UPI.',
        for (final l in lines) ...[
          if (l.quantity <= 0) '${l.name}: choose how many came back.',
          if (l.refundPaise < 0) '${l.name}: the amount cannot be negative.',
        ],
      ];
}
