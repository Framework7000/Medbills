import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:nuskha_pms/data/direct_transactions.dart' show DirectValue;

/// Firestore's web address in front of [db], as strict as the real one about
/// what it is asked and about records that have changed meanwhile.
class RestStore extends http.BaseClient {
  RestStore(this.db);
  final FirebaseFirestore db;

  static const root = 'projects/test/databases/(default)/documents';

  /// What was asked: `batchGet 7`, `commit 3`, …
  final asked = <String>[];

  /// Something that happens once, just before what was read is written.
  Future<void> Function()? meanwhile;
  bool offline = false;
  bool answerLost = false;

  /// Said to the next questions in place of an answer.
  final sayInstead = <http.Response>[];

  static http.Response problem(int http_, String status) =>
      http.Response(jsonEncode({'error': {'code': http_, 'status': status, 'message': '$status.'}}), http_);

  final _known = <String, (String, int)>{};
  int _changes = 0;

  /// A record as it is now, and the moment it was last changed.
  Future<(Map<String, Object?>?, String?)> _now(String path) async {
    final snap = await db.doc(path).get();
    if (!snap.exists) return (null, null);
    final fields = DirectValue.fields(snap.data()!);
    final text = jsonEncode(fields), before = _known[path];
    if (before == null || before.$1 != text) _known[path] = (text, ++_changes);
    return (fields, '2026-12-26T10:00:00.${'${_known[path]!.$2}'.padLeft(6, '0')}Z');
  }

  static String _path(Object? name) {
    if (name is! String || !name.startsWith('$root/')) throw FormatException('Wrong name: $name');
    return name.substring(root.length + 1);
  }

  Future<http.Response> _answer(http.Request request) async {
    if (offline) throw http.ClientException('No internet', request.url);
    if (request.method != 'POST' || !'${request.headers['authorization']}'.startsWith('Bearer ')) {
      return problem(401, 'UNAUTHENTICATED');
    }
    if (sayInstead.isNotEmpty) return sayInstead.removeAt(0);
    final what = request.url.path.split(':').last, body = jsonDecode(request.body) as Map<String, dynamic>;
    if (request.url.path != '/v1/$root:$what') throw FormatException('Wrong address: ${request.url}');
    switch (what) {
      case 'batchGet':
        final names = body['documents'] as List;
        asked.add('batchGet ${names.length}');
        final answer = <Map<String, Object?>>[];
        for (final name in names) {
          final (fields, version) = await _now(_path(name));
          answer.add(fields == null
              ? {'missing': name, 'readTime': '2026-12-26T10:00:00Z'}
              : {
                  'found': {'name': name, 'fields': fields, 'createTime': '2026-12-01T10:00:00Z', 'updateTime': version},
                  'readTime': '2026-12-26T10:00:00Z',
                });
        }
        // The server answers in any order it likes.
        return http.Response.bytes(utf8.encode(jsonEncode(answer.reversed.toList())), 200);
      case 'commit':
        final writes = (body['writes'] as List).cast<Map<String, dynamic>>();
        asked.add('commit ${writes.length}');
        final first = meanwhile;
        meanwhile = null;
        await first?.call();
        for (final w in writes) {
          final path = _path(w['verify'] ?? w['delete'] ?? (w['update'] as Map)['name']);
          final (_, version) = await _now(path);
          switch (w['currentDocument'] as Map?) {
            case null:
              break;
            case {'exists': true} when version != null:
            case {'exists': false} when version == null:
            case {'updateTime': final String v} when v == version:
              break;
            case {'exists': false}:
              return problem(409, 'ALREADY_EXISTS');
            case _:
              return problem(400, 'FAILED_PRECONDITION');
          }
        }
        for (final w in writes) {
          if (w case {'update': {'name': final String name, 'fields': final Map fields}}) {
            final data = _strict(fields), mask = (w['updateMask'] as Map?)?['fieldPaths'] as List?;
            if (mask == null) {
              await db.doc(_path(name)).set(data);
            } else {
              if (mask.toSet().difference(data.keys.toSet()).isNotEmpty) throw FormatException('Mask without a value: $mask');
              await db.doc(_path(name)).update(data);
            }
          } else if (w case {'delete': final String name}) {
            await db.doc(_path(name)).delete();
          }
        }
        if (answerLost) {
          answerLost = false;
          throw http.ClientException('Connection closed', request.url);
        }
        return http.Response(jsonEncode({'writeResults': [for (final _ in writes) {}], 'commitTime': '2026-12-26T10:00:01Z'}), 200);
      default:
        return problem(404, 'NOT_FOUND');
    }
  }

  /// Reads values, but only in the exact form the real server takes.
  static Map<String, dynamic> _strict(Map fields) {
    void check(Object? v) {
      if (v is! Map || v.length != 1) throw FormatException('Not one value: $v');
      switch (v) {
        case {'integerValue': final String n} when int.tryParse(n) != null:
        case {'timestampValue': final String t} when RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d{1,9})?Z$').hasMatch(t):
        case {'stringValue': String _}:
        case {'booleanValue': bool _}:
        case {'doubleValue': num _}:
        case {'nullValue': null}:
          break;
        case {'mapValue': {'fields': final Map inner}}:
          inner.values.forEach(check);
        case {'arrayValue': {'values': final List inner}}:
          inner.forEach(check);
        case _:
          throw FormatException('Not a value Firestore takes: $v');
      }
    }

    fields.values.forEach(check);
    return DirectValue.map(fields);
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final r = await _answer(request as http.Request);
    return http.StreamedResponse(Stream.value(r.bodyBytes), r.statusCode, headers: r.headers);
  }
}
