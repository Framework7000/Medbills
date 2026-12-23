import '../models/sale_invoice.dart';

/// What the shop knows of a customer from the mobile number on earlier bills.
class KnownCustomer {
  const KnownCustomer({required this.name, required this.lastBill, required this.bills});

  /// Empty when no bill had a name.
  final String name;
  final SaleInvoice lastBill;
  final int bills;

  /// The ten digits of an Indian mobile number however it was typed, or null
  /// while it isn't one (yet).
  static String? mobileOf(String typed) {
    var digits = typed.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 11 && digits.startsWith('0')) digits = digits.substring(1);
    if (digits.length == 12 && digits.startsWith('91')) digits = digits.substring(2);
    return digits.length == 10 ? digits : null;
  }

  /// The ways [mobile] may be written on an old bill.
  static List<String> spellings(String mobile) {
    final m = mobileOf(mobile);
    if (m == null) return const [];
    final halves = '${m.substring(0, 5)} ${m.substring(5)}';
    return [m, '0$m', '91$m', '+91$m', '+91 $m', halves, '+91 $halves'];
  }

  /// Those of [sales] made for [mobile], in the same order.
  static Iterable<SaleInvoice> billsOf(Iterable<SaleInvoice> sales, String mobile) {
    final wanted = mobileOf(mobile);
    return wanted == null ? const [] : sales.where((s) => mobileOf(s.customerPhone) == wanted);
  }

  /// From this customer's bills; a cancelled one (or the old copy of an
  /// edited one) is no bill. Null if there is none.
  static KnownCustomer? from(Iterable<SaleInvoice> bills) {
    final kept = bills.where((s) => !s.isCancelled).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (kept.isEmpty) return null;
    return KnownCustomer(
      name: kept.map((s) => s.customerName.trim()).firstWhere((n) => n.isNotEmpty && n != SaleInvoice.walkIn, orElse: () => ''),
      lastBill: kept.first,
      bills: kept.length,
    );
  }
}
