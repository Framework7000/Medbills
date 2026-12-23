import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/date_value.dart';
import '../platform/device_notes.dart';
import 'cart.dart';

/// A note that is written again and again: while one write runs, only the
/// newest text waits for the next.
class KeptNote {
  KeptNote(this._notes, this.key);
  final DeviceNotes _notes;
  final String key;

  Map<String, dynamic>? _next;
  bool _waiting = false;
  Future<void>? _running;

  /// Null removes it. Completes when it is on the device; a device that
  /// cannot keep notes never stops the counter.
  Future<void> write(Map<String, dynamic>? value) {
    _next = value;
    _waiting = true;
    return _running ??= _writeAll();
  }

  Future<void> _writeAll() async {
    try {
      while (_waiting) {
        _waiting = false;
        final value = _next;
        try {
          await _notes.write(key, value == null ? null : jsonEncode(value));
        } catch (_) {}
      }
    } finally {
      _running = null;
    }
  }

  Future<Map<String, dynamic>?> read() async {
    try {
      final text = await _notes.read(key);
      if (text == null) return null;
      final value = jsonDecode(text);
      return value is Map<String, dynamic> ? value : null;
    } catch (_) {
      return null; // unreadable: as if there was none
    }
  }
}

/// Brings back the bill that was on the counter when the app closed (a power
/// cut, an update, a phone that put the app away), and from then on keeps
/// the one being made.
Future<void> keepBill(CartNotifier cart, KeptNote note) async {
  final saved = await note.read();
  if (!cart.mounted) return;
  Future<void> keep(CartState bill) => note.write(!bill.hasAnything
      ? null
      : {'at': (bill.broughtBackAt ?? DateTime.now()).millisecondsSinceEpoch, 'bill': bill.toMap()});

  try {
    if (saved != null && !cart.hasAnything) {
      final bill = CartState.fromMap(
        Map<String, dynamic>.from(saved['bill'] as Map),
        broughtBackAt: readDate(saved['at']) ?? DateTime.now(),
      );
      if (bill.hasAnything) cart.load(bill);
    }
  } catch (_) {
    // A note from another version of the app: nothing to bring back.
  }
  cart
    ..keep = keep
    ..addListener(keep, fireImmediately: false);
  // Something was put on the bill before the note had been read.
  if (cart.hasAnything && cart.bill.broughtBackAt == null) await keep(cart.bill);
}

/// A bill put aside at the counter while the next customer is served. It
/// holds no stock: what is still there is checked when the sale is saved.
class HeldBill {
  const HeldBill({required this.id, required this.at, required this.cart});
  final String id;
  final DateTime at;
  final CartState cart;

  /// What its chip says: the customer, else the first medicine.
  String get label {
    if (cart.customerName.trim().isNotEmpty) return cart.customerName.trim();
    final names = [for (final l in cart.lines) l.name, for (final r in cart.returns) r.name];
    if (names.isEmpty) return 'Bill';
    final others = names.toSet().length - 1;
    return others > 0 ? '${names.first} +$others' : names.first;
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'at': at.millisecondsSinceEpoch,
        'bill': cart.toMap(),
      };

  factory HeldBill.fromMap(Map<String, dynamic> m) => HeldBill(
        id: readString(m['id']),
        at: readDate(m['at']) ?? DateTime.now(),
        cart: CartState.fromMap(Map<String, dynamic>.from(m['bill'] as Map)),
      );
}

/// The bills on hold on this counter, oldest first; kept on the device, so
/// they are still there after a restart.
class HeldBills extends StateNotifier<List<HeldBill>> {
  HeldBills(this._note) : super(const []) {
    _load();
  }
  final KeptNote? _note;

  Future<void> _load() async {
    final saved = await _note?.read();
    if (!mounted || saved == null) return;
    final before = <HeldBill>[];
    for (final m in (saved['bills'] as List?) ?? const []) {
      try {
        before.add(HeldBill.fromMap(Map<String, dynamic>.from(m as Map)));
      } catch (_) {
        // One that cannot be read does not take the others with it.
      }
    }
    if (before.isNotEmpty) _set([...before, ...state]);
  }

  void _set(List<HeldBill> bills) {
    state = bills;
    _note?.write(bills.isEmpty ? null : {'bills': [for (final b in bills) b.toMap()]});
  }

  void hold(CartState cart, {DateTime? now}) {
    if (!cart.hasAnything) return;
    final at = now ?? DateTime.now();
    _set([...state, HeldBill(id: '${at.microsecondsSinceEpoch}', at: at, cart: cart)]);
  }

  /// Takes bill [id] off hold; null if it is no longer there.
  HeldBill? take(String id) {
    final bill = state.where((b) => b.id == id).firstOrNull;
    if (bill != null) _set([for (final b in state) if (b.id != id) b]);
    return bill;
  }

  /// The phone took back scan [eventId], which is on a bill on hold. False
  /// when none of them has it.
  bool undoScan(String eventId) {
    final bill = state.where((b) => b.cart.scans.containsKey(eventId)).firstOrNull;
    if (bill == null) return false;
    final cart = CartNotifier()..load(bill.cart);
    cart.undoScan(eventId);
    final left = cart.bill;
    cart.dispose();
    _set([
      for (final b in state)
        if (b.id != bill.id) b else if (left.hasAnything) HeldBill(id: b.id, at: b.at, cart: left),
    ]);
    return true;
  }
}
