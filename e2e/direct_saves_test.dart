// Every kind of save, the direct way, to the real Firestore server software
// under the shop's own rules (a local emulator; e2e/run.sh starts it).
import 'dart:convert';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nuskha_pms/data/direct_transactions.dart';
import 'package:nuskha_pms/data/firestore_pharmacy_repository.dart';
import 'package:nuskha_pms/data/pharmacy_repository.dart';

import '../test/data/pharmacy_repository_test.dart' show contract, counter, owner;
import '../test/support/fixtures.dart';

const _project = 'demo-medbills';
const _root = 'projects/$_project/databases/(default)/documents';
final _host = Uri.parse('http://127.0.0.1:8080');
const _admin = {'Authorization': 'Bearer owner', 'Content-Type': 'application/json'};

String _proofOf(Actor who) {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  String part(Map<String, Object> m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'none', 'typ': 'JWT'})}.${part({
        'iss': 'https://securetoken.google.com/$_project', 'aud': _project, 'auth_time': now, 'iat': now, 'exp': now + 3600,
        'sub': who.uid, 'user_id': who.uid, 'firebase': {'sign_in_provider': 'password', 'identities': <String, Object>{}},
      })}.';
}

/// Asks the emulator, and keeps [db] the same as what the emulator holds, so
/// that the shop's tests can look at the result as they always do.
class _Emulator extends http.BaseClient {
  _Emulator(this.db);
  final FakeFirebaseFirestore db;
  final _real = http.Client();
  final _there = <String, String>{};
  final answers = <String>[];

  Uri _of(String path) => _host.replace(path: '/v1/$_root/$path');

  /// An empty store with its two people, before the first question.
  late final _ready = _start();
  Future<void> _start() async {
    final r = await _real.delete(_host.replace(path: '/emulator/v1/projects/$_project/databases/(default)/documents'));
    if (r.statusCode != 200) throw StateError('No emulator: ${r.body}');
    for (final (who, role) in [(owner, 'owner'), (counter, 'counterStaff')]) {
      await _put('users/${who.uid}', {'uid': who.uid, 'storeId': storeId, 'role': role, 'active': true, 'name': who.name});
    }
    await _put('stores/$storeId', {'storeId': storeId, 'name': 'Test Pharmacy'});
  }

  Future<void> _put(String path, Map<String, Object?> data) async {
    final r = await _real.patch(_of(path), headers: _admin, body: jsonEncode({'fields': DirectValue.fields(data)}));
    if (r.statusCode != 200) throw StateError(r.body);
  }

  /// What the app saved without a transaction went to [db] alone.
  Future<void> _bring(String path) async {
    final snap = await db.doc(path).get();
    if (!snap.exists) return;
    final text = jsonEncode(DirectValue.fields(snap.data()!));
    if (_there[path] == text) return;
    await _put(path, snap.data()!);
    _there[path] = text;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    await _ready;
    final asked = request as http.Request, body = jsonDecode(asked.body) as Map<String, dynamic>;
    String path(Object? name) => (name! as String).substring(_root.length + 1);
    final writes = [for (final w in (body['writes'] as List?) ?? const []) w as Map];
    for (final name in [...?body['documents'] as List?, for (final w in writes) w['verify'] ?? (w['update'] as Map)['name']]) {
      await _bring(path(name));
    }
    final answer = await _real.post(asked.url, headers: asked.headers, body: asked.body);
    answers.add('${asked.url.path.split(':').last} ${answer.statusCode}');
    if (answer.statusCode == 200) {
      for (final w in writes) {
        if (w['verify'] != null) continue;
        final p = path((w['update'] as Map)['name']);
        final saved = jsonDecode((await _real.get(_of(p), headers: _admin)).body) as Map;
        final data = DirectValue.map(saved['fields'] as Map?);
        await db.doc(p).set(data);
        _there[p] = jsonEncode(DirectValue.fields(data));
      }
    }
    return http.StreamedResponse(Stream.value(answer.bodyBytes), answer.statusCode, headers: answer.headers);
  }
}

void main() {
  late FakeFirebaseFirestore db;
  late _Emulator server;

  FirestorePharmacyRepository as(Actor actor) => FirestorePharmacyRepository(db,
      storeId: storeId,
      actor: actor,
      direct: DirectTransactions(project: _project, host: _host, client: server, token: (_) async => _proofOf(actor)));

  contract((actor) {
    db = FakeFirebaseFirestore();
    db.collection('stores').doc(storeId).set({'storeId': storeId, 'name': 'Test Pharmacy'});
    server = _Emulator(db);
    return as(actor);
  }, as: as);

  tearDown(() => expect(server.answers.where((a) => a.endsWith(' 200')), isNotEmpty));
}
