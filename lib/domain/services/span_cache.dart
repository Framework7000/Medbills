/// Keeps what was read of a list that only grows by date (bills, returns),
/// so each stretch of time is read from the store once, not again on every
/// new sale.
class SpanCache<T> {
  SpanCache({required this.read, required this.idOf, required this.dateOf, DateTime Function()? now})
      : _now = now ?? DateTime.now;

  /// Reads everything dated in [from, to). `fromServer` false means the
  /// answer may be missing some (offline): it is shown but read again later.
  final Future<({List<T> items, bool fromServer})> Function(DateTime from, DateTime to) read;
  final String Function(T item) idOf;
  final DateTime Function(T item) dateOf;
  final DateTime Function() _now;

  /// The newest hour is always read again: another device's clock can be a
  /// little behind, so something "dated" a few minutes ago may still arrive.
  static const settle = Duration(hours: 1);

  final _items = <String, T>{};

  /// Stretches fully read, in order, never touching or overlapping.
  final _covered = <({DateTime from, DateTime to})>[];

  /// Reads the parts of [from, to) not read before. False when offline left
  /// some of it uncertain.
  Future<bool> ensure(DateTime from, DateTime to) async {
    var whole = true;
    for (final gap in missing(from, to)) {
      final settled = _now().subtract(settle);
      final page = await read(gap.from, gap.to);
      put(page.items);
      if (page.fromServer) {
        _cover(gap.from, gap.to.isBefore(settled) ? gap.to : settled);
      } else {
        whole = false;
      }
    }
    return whole;
  }

  /// Adds or replaces items that arrived another way (the live lists).
  void put(Iterable<T> items) {
    for (final x in items) {
      _items[idOf(x)] = x;
    }
  }

  /// What is known in [from, to), newest first.
  List<T> between(DateTime from, DateTime to) => [
        for (final x in _items.values)
          if (!dateOf(x).isBefore(from) && dateOf(x).isBefore(to)) x,
      ]..sort((a, b) => dateOf(b).compareTo(dateOf(a)));

  /// The stretches of [from, to) still to be read.
  List<({DateTime from, DateTime to})> missing(DateTime from, DateTime to) {
    final gaps = <({DateTime from, DateTime to})>[];
    var at = from;
    for (final c in _covered) {
      if (!c.to.isAfter(at)) continue;
      if (!c.from.isBefore(to)) break;
      if (c.from.isAfter(at)) gaps.add((from: at, to: c.from));
      at = c.to;
    }
    if (at.isBefore(to)) gaps.add((from: at, to: to));
    return gaps;
  }

  /// Forgets that [from, to) was read, so the next [ensure] reads it afresh
  /// (the Refresh button).
  void forget(DateTime from, DateTime to) {
    final kept = <({DateTime from, DateTime to})>[
      for (final c in _covered) ...[
        if (c.from.isBefore(from)) (from: c.from, to: c.to.isBefore(from) ? c.to : from),
        if (c.to.isAfter(to)) (from: c.from.isAfter(to) ? c.from : to, to: c.to),
      ],
    ];
    _covered
      ..clear()
      ..addAll(kept);
  }

  void _cover(DateTime from, DateTime to) {
    if (!from.isBefore(to)) return;
    var a = from, b = to;
    _covered.removeWhere((c) {
      if (c.to.isBefore(a) || c.from.isAfter(b)) return false;
      if (c.from.isBefore(a)) a = c.from;
      if (c.to.isAfter(b)) b = c.to;
      return true;
    });
    _covered
      ..add((from: a, to: b))
      ..sort((x, y) => x.from.compareTo(y.from));
  }
}
