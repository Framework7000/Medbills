import '../models/sale_invoice.dart';

typedef Doctor = ({String name, String registration});

/// The doctors on earlier prescriptions, so that one who writes every day is
/// not typed in every time.
class KnownDoctors {
  /// The latest first; each registration number once, with its latest name.
  static List<Doctor> from(Iterable<SaleInvoice> sales) {
    final written = sales.where((s) => !s.isCancelled && s.prescription != null).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final byNumber = <String, Doctor>{};
    for (final s in written) {
      final name = s.prescription!.doctorName.trim();
      final registration = s.prescription!.doctorRegistrationNumber.trim().toUpperCase();
      if (name.isEmpty || registration.isEmpty) continue;
      byNumber.putIfAbsent(registration, () => (name: name, registration: registration));
    }
    return byNumber.values.toList();
  }

  /// Those with a word (or a registration number) that begins as [typed];
  /// everyone while nothing is typed. "Dr", dots and spaces don't matter.
  static Iterable<Doctor> matching(List<Doctor> doctors, String typed) {
    final q = _plain(typed);
    if (q.isEmpty) return doctors;
    return doctors.where((d) => ' ${_plain(d.name)}'.contains(' $q') || d.registration.toLowerCase().startsWith(q));
  }

  static String _plain(String name) => name
      .toLowerCase()
      .replaceAll('.', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceFirst(RegExp(r'^dr( |$)'), '');
}
