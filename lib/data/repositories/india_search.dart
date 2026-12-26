import 'dart:typed_data';

import 'global_catalogue_repository.dart' show CatalogueEntry;
import 'india_search_inline.dart' if (dart.library.io) 'india_search_isolate.dart' as impl;

/// Looks things up among all medicines of India (see IndiaCatalogue) without
/// holding up the screen: going through 2.5 lakh names takes a moment, and
/// it is asked for with every letter typed.
abstract interface class IndiaSearch {
  /// Reads the bundled files and keeps them ready.
  static Future<IndiaSearch> open(Uint8List gzipped, String aliasesTsv) => impl.open(gzipped, aliasesTsv);

  /// See IndiaCatalogue.search. While one search runs, only the latest of
  /// those that wait is worth doing: the others find nothing.
  Future<List<CatalogueEntry>> search(String query, {int limit = 40});

  /// See IndiaCatalogue.byBrand.
  Future<CatalogueEntry?> byBrand(String brand);

  void close();
}
