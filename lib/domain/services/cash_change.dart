/// What to give back when the customer pays with a bigger note.
class CashChange {
  /// The round amounts a customer is likely to hand over for [paise], and
  /// the change for each; none when the amount is itself a round one.
  static List<({int givenPaise, int backPaise})> forAmount(int paise) {
    if (paise <= 0) return const [];
    final given = <int>{};
    for (final note in const [5000, 10000, 50000]) {
      given.add((paise + note - 1) ~/ note * note);
    }
    return [
      for (final g in given.toList()..sort())
        if (g > paise) (givenPaise: g, backPaise: g - paise),
    ];
  }
}
