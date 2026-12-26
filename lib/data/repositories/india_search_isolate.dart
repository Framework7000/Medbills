import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'global_catalogue_repository.dart' show CatalogueEntry;
import 'india_catalogue.dart';
import 'india_search.dart';

/// The list lives in an isolate of its own, which answers one question after
/// the other.
Future<IndiaSearch> open(Uint8List gzipped, String aliasesTsv) async {
  final answers = ReceivePort('all medicines of India');
  final events = answers.asBroadcastStream();
  final isolate = await Isolate.spawn(
    _live,
    (answers.sendPort, TransferableTypedData.fromList([gzipped]), aliasesTsv),
    onError: answers.sendPort,
    debugName: 'all medicines of India',
  );
  final first = await events.first;
  if (first is! SendPort) {
    answers.close();
    isolate.kill();
    throw StateError('The list of all medicines could not be read: $first');
  }
  return _Remote(isolate, answers, events, first);
}

typedef _Question = ({int id, String words, int limit, bool brand});

void _live((SendPort, TransferableTypedData, String) start) {
  final (answer, files, aliases) = start;
  final all = IndiaCatalogue.fromAssets((files.materialize().asUint8List(), aliases));
  final questions = ReceivePort();
  answer.send(questions.sendPort);
  questions.listen((q) {
    final (:id, :words, :limit, :brand) = q as _Question;
    answer.send((id, brand ? [?all.byBrand(words)] : all.search(words, limit: limit)));
  });
}

class _Remote implements IndiaSearch {
  _Remote(this._isolate, this._answers, Stream<dynamic> events, this._ask) {
    events.listen((a) {
      if (a is (int, List<CatalogueEntry>)) {
        _waiting.remove(a.$1)?.complete(a.$2);
      } else {
        // It broke down: nobody waits for ever.
        for (final w in _waiting.values) {
          w.complete(const []);
        }
        _waiting.clear();
      }
    });
  }

  final Isolate _isolate;
  final ReceivePort _answers;
  final SendPort _ask;
  final _waiting = <int, Completer<List<CatalogueEntry>>>{};
  int _last = 0;

  Future<List<CatalogueEntry>> _put(String words, {int limit = 40, bool brand = false}) {
    final done = _waiting[++_last] = Completer<List<CatalogueEntry>>();
    _ask.send((id: _last, words: words, limit: limit, brand: brand));
    return done.future;
  }

  /// The search that runs, and the one to do next.
  Future<void>? _running;
  (String, int, Completer<List<CatalogueEntry>>)? _next;

  @override
  Future<List<CatalogueEntry>> search(String query, {int limit = 40}) {
    _next?.$3.complete(const []);
    final wanted = Completer<List<CatalogueEntry>>();
    _next = (query, limit, wanted);
    _running ??= _work();
    return wanted.future;
  }

  Future<void> _work() async {
    while (_next != null) {
      final (words, limit, wanted) = _next!;
      _next = null;
      wanted.complete(await _put(words, limit: limit));
    }
    _running = null;
  }

  @override
  Future<CatalogueEntry?> byBrand(String brand) async => (await _put(brand, brand: true)).firstOrNull;

  @override
  void close() {
    _isolate.kill();
    _answers.close();
  }
}
