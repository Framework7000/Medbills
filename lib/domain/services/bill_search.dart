import '../models/sale_invoice.dart';

/// Whether [sale] is what someone typing [query] is looking for: its number,
/// the customer, their mobile, the patient, or a medicine on it. [query] is
/// trimmed and in lower case.
bool billMatches(SaleInvoice sale, String query) {
  if (query.isEmpty) return true;
  final digits = query.replaceAll(RegExp(r'\D'), '');
  return sale.invoiceNumber.toLowerCase().contains(query) ||
      sale.customerName.toLowerCase().contains(query) ||
      (digits.length >= 3 && sale.customerPhone.replaceAll(RegExp(r'\D'), '').contains(digits)) ||
      (sale.prescription?.patientName.toLowerCase().contains(query) ?? false) ||
      sale.lines.any((l) => l.name.toLowerCase().contains(query));
}
