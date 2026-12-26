import 'dart:async';
import 'dart:convert';
import 'dart:math' show Random;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;

import 'direct_client_io.dart' if (dart.library.js_interop) 'direct_client_web.dart';

/// This save can't go the direct way; it goes through the SDK then.
class NotThisWay implements Exception {
  const NotThisWay(this.why);
  final Object why;

  @override
  String toString() => 'NotThisWay: $why';
}

/// Saves over Firestore's web address instead of through its Windows SDK.
///
/// On Windows the SDK fetches the records of a transaction one by one, and
/// the whole app stands still until each has come from the server: a bill
/// with five medicines froze the counter twelve times. Here all of them are
/// asked for at once, nothing waits, and two short trips save the bill.
///
/// It is the same transaction with the same promises: if anything it read has
/// changed before it is written, nothing is written and it runs again on
/// fresh records; and the store's rules decide as always. (Firestore's own
/// small web SDK works just like this.)
class DirectTransactions {
  DirectTransactions({
    required String project,
    required Future<String?> Function(bool fresh) token,
    http.Client? client,
    Uri? host,
    this.patience = const Duration(seconds: 15),
    DateTime Function()? now,
  })  : _root = 'projects/$project/databases/(default)/documents',
        _ask = token,
        _client = client ?? directClient(),
        _host = host ?? Uri.parse('https://firestore.googleapis.com'),
        _now = now ?? DateTime.now;

  final String _root;
  final Future<String?> Function(bool fresh) _ask;
  final http.Client _client;
  final Uri _host;
  final DateTime Function() _now;

  /// How long one answer may take.
  final Duration patience;

  /// How often one save is tried when others change the same records.
  static const _tries = 5;

  DateTime? _restsUntil;
  int _failures = 0;

  /// False for a while after it didn't work, so that not every save has to
  /// find that out again: ten minutes, and longer each time it fails anew.
  bool get usable => _restsUntil == null || _now().isAfter(_restsUntil!);
  void rest() {
    _failures++;
    _restsUntil = _now().add(Duration(minutes: 10 * _failures * _failures));
  }

  void close() => _client.close();

  Future<T> run<T>(Future<T> Function(Transaction tx) body) async {
    final since = Stopwatch()..start();
    for (var round = 1;; round++) {
      final tx = DirectTransaction._(this);
      try {
        final result = await body(tx);
        await tx._commit();
        _failures = 0;
        return result;
      } on FirebaseException catch (e) {
        final most = switch (e.code) {
          // Someone else was faster: once more, on fresh records.
          'aborted' || 'failed-precondition' || 'already-exists' => _tries,
          // The connection broke, perhaps only the answer was lost: whoever
          // saves looks first whether it is on record already.
          'unavailable' || 'internal' || 'unknown' || 'cancelled' => 2,
          _ => 1,
        };
        // Whoever has waited that long is told, and may try again.
        if (round >= most || since.elapsed > const Duration(seconds: 5)) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 60 * round * round + Random().nextInt(120)));
      }
    }
  }

  // ------------------------------------------------------------ who asks

  String? _token;
  DateTime? _tokenEnds;

  /// The proof of who is signed in. It is good for an hour; the app is asked
  /// for it only when it has nearly run out.
  Future<String> _whoAsks({required bool fresh}) async {
    final known = _token, ends = _tokenEnds;
    final old = ends != null && !_now().isBefore(ends.subtract(const Duration(minutes: 3)));
    if (!fresh && known != null && ends != null && !old) return known;
    final String? token;
    try {
      token = await _ask(fresh || old).timeout(const Duration(seconds: 8));
    } on FirebaseException catch (e) {
      // Without internet no new proof: that says nothing against this way.
      if (e.code == 'network-request-failed') throw _failure('unavailable', '${e.message}');
      throw NotThisWay(e);
    } catch (e) {
      throw NotThisWay(e);
    }
    if (token == null) throw const NotThisWay('nobody is signed in');
    _token = token;
    _tokenEnds = _endOf(token);
    return token;
  }

  static DateTime? _endOf(String token) {
    try {
      final words = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(token.split('.')[1])))) as Map;
      return DateTime.fromMillisecondsSinceEpoch((words['exp'] as num).toInt() * 1000);
    } catch (_) {
      return null; // asked for each time, then
    }
  }

  // --------------------------------------------------- question and answer

  Future<Object?> _post(String what, Map<String, Object?> question) async {
    final body = jsonEncode(question);
    for (var again = false;; again = true) {
      final proof = await _whoAsks(fresh: again);
      final http.Response answer;
      try {
        answer = await _client
            .post(
              _host.replace(path: '/v1/$_root:$what'),
              headers: {'Authorization': 'Bearer $proof', 'Content-Type': 'application/json'},
              body: body,
            )
            .timeout(patience);
      } on TimeoutException {
        throw _failure('deadline-exceeded', 'No answer in time.');
      } on http.ClientException catch (e) {
        throw _failure('unavailable', e.message);
      } catch (e) {
        throw NotThisWay(e); // no safe connection, for one
      }
      Object? said;
      try {
        said = jsonDecode(utf8.decode(answer.bodyBytes));
      } catch (_) {
        throw NotThisWay('answer ${answer.statusCode} is no JSON');
      }
      if (answer.statusCode == 200) return said;
      final problem = switch (said) {
        {'error': final Map problem} => problem,
        [{'error': final Map problem}, ...] => problem,
        _ => const {},
      };
      final code = '${problem['status'] ?? ''}'.toLowerCase().replaceAll('_', '-');
      switch (code) {
        case 'unauthenticated' when !again:
          continue; // the proof was too old: with a new one
        case '' || 'unauthenticated' || 'invalid-argument' || 'not-found' || 'unimplemented' || 'out-of-range':
          throw NotThisWay('${answer.statusCode} $code: ${problem['message']}');
        default:
          throw _failure(code, '${problem['message']}');
      }
    }
  }

  static FirebaseException _failure(String code, String message) =>
      FirebaseException(plugin: 'cloud_firestore', code: code, message: message);
}

/// One try of one save. Looks to the save like the SDK's own transaction.
class DirectTransaction implements Transaction {
  DirectTransaction._(this._way);
  final DirectTransactions _way;

  /// Fetched already ([ahead]), with the time each was last changed.
  final _ahead = <String, (Map<String, dynamic>?, String?)>{};

  /// What the save has looked at, and which version of it (null: not there).
  final _seen = <String, String?>{};
  final _written = <String>{};
  final _writes = <Map<String, Object?>>[];

  String _name(String path) => '${_way._root}/$path';

  /// Fetches records in one go that will be asked for next.
  Future<void> ahead(Iterable<DocumentReference<Object?>> refs) async {
    final paths = {for (final r in refs) r.path}.difference(_ahead.keys.toSet());
    if (paths.isEmpty) return;
    if (_writes.isNotEmpty) throw StateError('A transaction reads first and writes afterwards.');
    final answer = await _way._post('batchGet', {
      'documents': [for (final p in paths) _name(p)],
    });
    final skip = _way._root.length + 1;
    for (final one in answer as List) {
      switch (one) {
        case {'found': {'name': final String name, 'updateTime': final String version} && final Map found}:
          _ahead[name.substring(skip)] = (DirectValue.map(found['fields'] as Map?), version);
        case {'missing': final String name}:
          _ahead[name.substring(skip)] = (null, null);
      }
    }
    final silent = paths.where((p) => !_ahead.containsKey(p));
    if (silent.isNotEmpty) throw NotThisWay('nothing said about ${silent.first}');
  }

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(DocumentReference<T> ref) async {
    if (_writes.isNotEmpty) throw StateError('A transaction reads first and writes afterwards.');
    await ahead([ref]);
    final (data, version) = _ahead[ref.path]!;
    _seen[ref.path] = version;
    return _Record(ref as DocumentReference<Map<String, dynamic>>, data) as DocumentSnapshot<T>;
  }

  @override
  Transaction set<T>(DocumentReference<T> ref, T data, [SetOptions? options]) {
    if (options != null) throw const NotThisWay('set with options');
    return _write(ref.path, {
      'update': {'name': _name(ref.path), 'fields': DirectValue.fields(data as Map<String, dynamic>)},
    }, blind: null);
  }

  @override
  Transaction update(DocumentReference ref, Map<Object, Object?> data) {
    for (final key in data.keys) {
      if (key is! String || !RegExp(r'^[a-zA-Z_]\w*$').hasMatch(key)) throw NotThisWay('field "$key"');
    }
    if (_seen.containsKey(ref.path) && _seen[ref.path] == null && !_written.contains(ref.path)) {
      throw DirectTransactions._failure('not-found', 'No record to update.');
    }
    return _write(ref.path, {
      'update': {'name': _name(ref.path), 'fields': DirectValue.fields(data.cast<String, Object?>())},
      'updateMask': {'fieldPaths': data.keys.toList()},
    }, blind: const {'exists': true});
  }

  @override
  Transaction delete(DocumentReference ref) => _write(ref.path, {'delete': _name(ref.path)}, blind: null);

  /// Writes only over the version that was looked at; over one nobody looked
  /// at as [blind] says.
  Transaction _write(String path, Map<String, Object?> write, {required Map<String, Object?>? blind}) {
    final only = _seen.containsKey(path) && !_written.contains(path) ? _still(_seen[path]) : blind;
    _writes.add({...write, 'currentDocument': ?only});
    _written.add(path);
    return this;
  }

  static Map<String, Object?> _still(String? version) => version == null ? {'exists': false} : {'updateTime': version};

  Future<void> _commit() async {
    if (_writes.isEmpty) return;
    await _way._post('commit', {
      'writes': [
        ..._writes,
        // What was only looked at must not have changed either.
        for (final MapEntry(key: path, value: version) in _seen.entries)
          if (!_written.contains(path)) {'verify': _name(path), 'currentDocument': _still(version)},
      ],
    });
  }
}

// It stands in for the SDK's own snapshot inside a transaction, nowhere else.
// ignore: subtype_of_sealed_class
class _Record implements DocumentSnapshot<Map<String, dynamic>> {
  _Record(this.reference, this._data);
  final Map<String, dynamic>? _data;

  @override
  final DocumentReference<Map<String, dynamic>> reference;
  @override
  String get id => reference.id;
  @override
  bool get exists => _data != null;
  @override
  Map<String, dynamic>? data() => _data;
  @override
  dynamic get(Object field) => _data![field];
  @override
  dynamic operator [](Object field) => get(field);
  @override
  SnapshotMetadata get metadata => throw UnsupportedError('Not known inside a transaction.');
}

/// Values as Firestore writes them in JSON.
abstract final class DirectValue {
  static Map<String, Object?> fields(Map<String, Object?> map) => {
        for (final MapEntry(:key, :value) in map.entries) key: of(value),
      };

  static Map<String, Object?> of(Object? value) => switch (value) {
        null => {'nullValue': null},
        final bool b => {'booleanValue': b},
        final int n => {'integerValue': '$n'},
        final double n => {'doubleValue': n.isFinite ? n : '$n'},
        final String s => {'stringValue': s},
        final DateTime t => {'timestampValue': t.toUtc().toIso8601String()},
        final Timestamp t => of(t.toDate()),
        final List<Object?> all => {
            'arrayValue': {'values': [for (final v in all) of(v)]},
          },
        final Map<Object?, Object?> map => {
            'mapValue': {
              'fields': {for (final MapEntry(:key, :value) in map.entries) key as String: of(value)},
            },
          },
        // Left to the SDK, which knows all kinds.
        _ => throw NotThisWay('a ${value.runtimeType}'),
      };

  static Map<String, dynamic> map(Map? fields) => {
        for (final MapEntry(:key, :value) in (fields ?? const {}).entries) key as String: from(value as Map),
      };

  static Object? from(Map value) => switch (value) {
        {'stringValue': final String s} => s,
        {'integerValue': final Object n} => int.parse('$n'),
        {'doubleValue': final Object n} => double.parse('$n'),
        {'booleanValue': final bool b} => b,
        {'timestampValue': final String t} => Timestamp.fromDate(DateTime.parse(t)),
        {'mapValue': final Map m} => map(m['fields'] as Map?),
        {'arrayValue': final Map a} => [for (final v in (a['values'] as List?) ?? const []) from(v as Map)],
        {'nullValue': _} => null,
        _ => throw NotThisWay('a ${value.keys.firstOrNull}'),
      };
}
