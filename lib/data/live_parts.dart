import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef StoreQuery = Query<Map<String, dynamic>>;

/// A long list of the store, followed live in parts.
///
/// For every change Firestore hands over the whole result of a query again,
/// record by record, on the thread that also draws the screen. With some
/// thousand batches in one query, and hundreds of bills in another, each sale
/// held the counter up for a moment. In parts only the one with the change in
/// it comes again, and of that only the changed records are read anew: all
/// others stay the very same objects.
///
/// The parts together must always be the whole list, each record in just one
/// of them. They are chosen from what is known already ([parts] gets nothing
/// at first). When they have become too uneven, better ones are opened beside
/// them and take over once they show exactly the same records.
class LiveParts<T> {
  LiveParts({
    required this.parts,
    required this.make,
    required this.tooUneven,
    this.limit,
    this.onParted,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final FutureOr<List<StoreQuery>> Function(List<T> known) parts;
  final T Function(QueryDocumentSnapshot<Map<String, dynamic>> doc) make;

  /// Whether parts of these lengths should be cut anew.
  final bool Function(List<int> lengths) tooUneven;

  /// Only so many from the start of the list, if not all.
  final int? limit;

  /// New parts have taken over, cut from this list.
  final void Function(List<T> known)? onParted;

  /// Every new cut reads the whole list once more, so not too often.
  static const between = Duration(minutes: 15);
  final DateTime Function() _now;
  DateTime? _cutAt;

  final _listeners = <MultiStreamController<List<T>>>{};
  List<_Part<T>> _shown = const [];
  List<_Part<T>>? _coming;
  Timer? _giveUp;

  /// Goes up whenever everything starts anew.
  int _round = 0;
  List<T>? _last;

  /// The whole list, live. All who listen share the same parts.
  Stream<List<T>> watch() => Stream.multi((c) {
        _listeners.add(c);
        c.onCancel = () {
          _listeners.remove(c);
          if (_listeners.isEmpty) _stop();
        };
        final last = _last;
        if (last != null) c.add(last);
        if (_listeners.length == 1) unawaited(_start());
      });

  Future<void> _start() async {
    final round = ++_round;
    try {
      final queries = await parts(const []);
      if (round != _round) return;
      _shown = _open(queries);
    } catch (e, s) {
      if (round == _round) _failed(e, s);
    }
  }

  void _stop() {
    _round++;
    _giveUp?.cancel();
    for (final p in [..._shown, ...?_coming]) {
      p.close();
    }
    _shown = const [];
    _coming = null;
    _last = null;
  }

  /// All of them are there before the first one speaks.
  List<_Part<T>> _open(List<StoreQuery> queries) {
    final opened = [for (final q in queries) _Part<T>(q, make)];
    scheduleMicrotask(() {
      for (final p in opened) {
        p.follow(() => _heard(p), (e, s) => _broke(p, e, s));
      }
    });
    return opened;
  }

  List<T>? _together(List<_Part<T>> parts) {
    if (parts.isEmpty || parts.any((p) => p.list == null)) return null;
    final all = [for (final p in parts) ...p.list!];
    return limit == null || all.length <= limit! ? all : all.sublist(0, limit);
  }

  void _heard(_Part<T> part) {
    if (_shown.contains(part)) {
      final all = _together(_shown);
      if (all == null) return;
      _last = all;
      for (final c in _listeners.toList()) {
        c.add(all);
      }
      final rested = _cutAt == null || _now().difference(_cutAt!) >= between;
      if (_coming == null && rested && tooUneven([for (final p in _shown) p.list!.length])) unawaited(_cutAnew(all));
    }
    if (_coming != null) _takeOver();
  }

  Future<void> _cutAnew(List<T> known) async {
    final round = _round;
    _cutAt = _now();
    _coming = const [];
    final queries = await parts(known);
    if (round != _round) return;
    _coming = _open(queries);
    // They never came to show the same (or the internet is away): it stays
    // as it is, and is tried again with the next change.
    _giveUp?.cancel();
    _giveUp = Timer(const Duration(seconds: 40), () {
      for (final p in _coming ?? <_Part<T>>[]) {
        p.close();
      }
      _coming = null;
    });
  }

  void _takeOver() {
    final next = _coming!, all = _together(next), now = _last;
    if (all == null || now == null) return;
    final ids = _ids(next);
    // Something is still on its way to one of them.
    if (all.length != now.length || !ids.containsAll(_ids(_shown))) return;
    _giveUp?.cancel();
    for (final p in _shown) {
      p.close();
    }
    _shown = next;
    _coming = null;
    onParted?.call(all);
  }

  /// The records of the whole list, as far as [limit] goes.
  Set<String> _ids(List<_Part<T>> parts) {
    final ids = [for (final p in parts) ...p.ids];
    return (limit == null || ids.length <= limit! ? ids : ids.sublist(0, limit)).toSet();
  }

  void _broke(_Part<T> part, Object e, StackTrace s) {
    if (_shown.contains(part)) return _failed(e, s);
    // Only the new parts: the ones shown go on.
    _giveUp?.cancel();
    for (final p in _coming ?? <_Part<T>>[]) {
      p.close();
    }
    _coming = null;
  }

  void _failed(Object e, StackTrace s) {
    final all = _listeners.toList();
    _stop();
    for (final c in all) {
      c
        ..addError(e, s)
        ..closeSync();
    }
    _listeners.clear();
  }
}

class _Part<T> {
  _Part(this._query, this._make);
  final StoreQuery _query;
  final T Function(QueryDocumentSnapshot<Map<String, dynamic>> doc) _make;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;
  bool _closed = false;

  /// What is in it, in the order of the query; null before the first answer.
  List<T>? list;
  final _kept = <String, T>{};
  Iterable<String> get ids => _kept.keys;

  void follow(void Function() heard, void Function(Object e, StackTrace s) broke) {
    if (_closed) return;
    _sub = _query.snapshots().listen((q) {
      try {
        _take(q);
      } catch (e, s) {
        return broke(e, s); // a record that can't be read: said, not hidden
      }
      heard();
    }, onError: broke);
  }

  void _take(QuerySnapshot<Map<String, dynamic>> q) {
    if (list != null) {
      for (final c in q.docChanges) {
        _kept.remove(c.doc.id); // read again below, if it is still there
      }
    }
    final before = Map.of(_kept);
    _kept.clear();
    list = [
      for (final d in q.docs) _kept[d.id] = before[d.id] ?? _make(d),
    ];
  }

  void close() {
    _closed = true;
    unawaited(_sub?.cancel());
  }
}

/// Where a device remembers how it cut a list into parts, so that the next
/// time it starts with them.
class PartsMemory {
  const PartsMemory();

  Future<List<String>?> load(String name) async {
    try {
      return (await SharedPreferences.getInstance()).getStringList('parts.$name');
    } catch (_) {
      return null; // it is cut again
    }
  }

  void save(String name, List<String> at) => unawaited(() async {
        try {
          await (await SharedPreferences.getInstance()).setStringList('parts.$name', at);
        } catch (_) {
          // Next time the list is followed whole at first, that is all.
        }
      }());
}
