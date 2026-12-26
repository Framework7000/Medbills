import 'dart:typed_data';

import 'global_catalogue_repository.dart' show CatalogueEntry;
import 'india_catalogue.dart';
import 'india_search.dart';

/// Where there are no isolates (the web demo): on the spot.
Future<IndiaSearch> open(Uint8List gzipped, String aliasesTsv) async =>
    _Inline(IndiaCatalogue.fromAssets((gzipped, aliasesTsv)));

class _Inline implements IndiaSearch {
  _Inline(this._all);
  final IndiaCatalogue _all;

  @override
  Future<List<CatalogueEntry>> search(String query, {int limit = 40}) async => _all.search(query, limit: limit);

  @override
  Future<CatalogueEntry?> byBrand(String brand) async => _all.byBrand(brand);

  @override
  void close() {}
}
