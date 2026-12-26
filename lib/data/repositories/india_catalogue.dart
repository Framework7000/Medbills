import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../domain/models/medicine.dart';
import '../../domain/services/pack_units.dart';
import '../../domain/models/schedule_type.dart';
import 'global_catalogue_repository.dart' show CatalogueEntry;

/// Every medicine sold in India that we have data for (≈2.46 lakh brands),
/// bundled with the app as `assets/catalogue/india.tsv.gz` — built by
/// `scripts/catalogue/build_catalogue.py` from the Indian Medicine Dataset
/// (MIT licence, prices as of Nov 2022). It is searched on the device and
/// never copied into the store database: a medicine becomes a store record
/// only when it is first stocked.
///
/// Schedule and GST come from the official lists, per salt (H1/X; 5% GST
/// from 22-09-2025). Everything else is UNKNOWN until the pharmacist
/// confirms it (Rule 11), and the brand data is not government data, so
/// picking one always opens the editor first.
///
/// The list stays one block of bytes, as it came out of the file, with a
/// second one to search in: as text of their own its 2.5 lakh lines took
/// more memory than a small counter has to spare, and longer to go through.
class IndiaCatalogue {
  IndiaCatalogue._(this._text, this._rows, this._keys, this._names, this._aliases);

  /// The file itself, and where each of its lines begins and ends.
  final Uint8List _text;
  final _Lines _rows;

  /// Per line, in small letters and digits only: the words of name, salt and
  /// maker with one blank around each, and the name in one piece
  /// ("dolo650tablet").
  final _Lines _keys;
  final _Lines _names;
  final List<MapEntry<String, String>> _aliases; // other name → canonical salt, longest first

  int get length => _rows.length;

  static const _columns = 11; // id name composition maker pack units mrp mrpAsOf schedule gst hsn

  /// Decodes the bundled files. Heavy (≈2.5 lakh rows): not on the UI
  /// thread (see IndiaSearch).
  static IndiaCatalogue fromAssets((List<int> gzipped, String aliasesTsv) files) =>
      _read(const GZipDecoder().decodeBytes(files.$1), files.$2);

  static IndiaCatalogue fromTsv(String tsv, String aliasesTsv) => _read(utf8.encode(tsv), aliasesTsv);

  static IndiaCatalogue _read(Uint8List text, String aliasesTsv) {
    const tab = 9, newline = 10, carriage = 13, blank = 32;
    final rows = _LinesBuilder(text), keys = _LinesBuilder(Uint8List(text.length + 64)), names = _LinesBuilder(Uint8List(text.length ~/ 3 + 64));
    var at = 0;
    while (at < text.length) {
      final from = at;
      // The ends of the first columns; the rest are only counted.
      var column = 0, name = 0, nameEnd = 0, makerEnd = 0;
      for (; at < text.length && text[at] != newline; at++) {
        if (text[at] != tab) continue;
        column++;
        if (column == 1) name = at + 1;
        if (column == 2) nameEnd = at;
        if (column == 4) makerEnd = at;
      }
      var end = at++;
      if (end > from && text[end - 1] == carriage) end--;
      if (column + 1 < _columns || nameEnd == name) continue;
      rows.mark(from, end);
      keys.begin();
      names.begin();
      keys.add(blank);
      var gap = true;
      for (var i = name; i < makerEnd; i++) {
        var c = text[i];
        if (c >= 65 && c <= 90) c += 32;
        if ((c >= 97 && c <= 122) || (c >= 48 && c <= 57)) {
          keys.add(c);
          if (i < nameEnd) names.add(c);
          gap = false;
        } else if (!gap) {
          keys.add(blank);
          gap = true;
        }
      }
      if (!gap) keys.add(blank);
      keys.end();
      names.end();
    }
    final aliases = <MapEntry<String, String>>[
      for (final line in const LineSplitter().convert(aliasesTsv))
        if (line.contains('\t')) MapEntry(line.split('\t')[0], line.split('\t')[1]),
    ]..sort((a, b) => b.key.length.compareTo(a.key.length));
    return IndiaCatalogue._(text, rows.done(), keys.done(), names.done(), aliases);
  }

  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  /// Medicines matching every word of [query] — brand, salt (under any of
  /// its names: amoxycillin = amoxicillin, PCM = paracetamol) or maker.
  /// Spaces and hyphens don't matter ("dolo650" finds "Dolo 650"). Brands
  /// starting with the query come first.
  List<CatalogueEntry> search(String query, {int limit = 40}) {
    var q = ' ${_norm(query)} ';
    if (q.trim().isEmpty) return const [];
    for (final a in _aliases) {
      if (q.contains(' ${a.key} ')) q = q.replaceAll(' ${a.key} ', ' ${a.value} ');
    }
    final words = [for (final t in q.trim().split(' ')) ascii.encode(t)];
    final squashed = ascii.encode(q.replaceAll(' ', ''));
    // The longest word is in the fewest lines: only those are looked at.
    final rare = words.reduce((a, b) => b.length > a.length ? b : a);
    final inKeys = _Finds(_keys, rare), inNames = _Finds(_names, rare), whole = _Finds(_names, squashed);
    final starts = <int>[];
    final others = <int>[];
    while (true) {
      final i = math.min(inKeys.line, math.min(inNames.line, whole.line));
      if (i == _Finds.none) break;
      final fits = whole.line == i || words.every((w) => identical(w, rare) || _keys.has(i, w) || _names.has(i, w));
      for (final f in [inKeys, inNames, whole]) {
        if (f.line == i) f.next();
      }
      if (!fits) continue;
      if (_names.begins(i, squashed) || _names.begins(i, words.first)) {
        starts.add(i);
        if (starts.length >= limit * 4) break;
      } else if (others.length < limit) {
        others.add(i);
      }
    }
    // Short names first, in the order of the list where they are as long.
    int byLength(int a, int b) {
      final c = _names.lengthOf(a).compareTo(_names.lengthOf(b));
      return c != 0 ? c : a.compareTo(b);
    }

    starts.sort(byLength);
    return [...starts, ...others].take(limit).map(_entry).toList();
  }

  /// The medicine a pack's printed brand names, when one clearly matches
  /// ("Dolo 650" → "Dolo 650 Tablet"), else null.
  CatalogueEntry? byBrand(String brand) {
    final b = _norm(brand).replaceAll(' ', '');
    if (b.length < 3) return null;
    for (final e in search(brand, limit: 10)) {
      if (_norm(e.medicine.name).replaceAll(' ', '').startsWith(b)) return e;
    }
    return null;
  }

  CatalogueEntry? byId(String id) {
    final wanted = utf8.encode('$id\t');
    for (var i = 0; i < _rows.length; i++) {
      if (_rows.begins(i, wanted)) return _entry(i);
    }
    return null;
  }

  CatalogueEntry _entry(int i) {
    final f = utf8.decode(Uint8List.sublistView(_text, _rows.from[i], _rows.to[i])).split('\t');
    // The source lists "bottle of 60 ml" as 60 units; a bottle is one unit.
    final units = PackUnits.forCatalogue(f[4], int.tryParse(f[5]) ?? 1);
    final medicine = Medicine(
      id: f[0],
      storeId: '',
      catalogueId: f[0],
      name: f[1],
      genericName: _titleCase(f[2]),
      manufacturer: f[3],
      type: '',
      packSizeLabel: _sentenceCase(f[4]),
      unitsPerPack: units < 1 ? 1 : units,
      hsnCode: f[10].isEmpty ? '300490' : f[10],
      gstRate: double.tryParse(f[9]) ?? 5.0,
      scheduleType: ScheduleType.fromString(f[8]),
      minStock: 0,
      shelfLocation: '',
      updatedAt: DateTime(2022, 11, 1),
    );
    return CatalogueEntry(medicine: medicine, referenceMrpPaise: int.tryParse(f[6]) ?? 0);
  }

  static String _titleCase(String s) => s
      .split(' ')
      .map((w) => w.isEmpty || RegExp(r'^\d').hasMatch(w) ? w : '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');

  static String _sentenceCase(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
}

/// Lines in one block of bytes.
class _Lines {
  _Lines(this.bytes, this.from, this.to);
  final Uint8List bytes;
  final Uint32List from;
  final Uint32List to;

  int get length => from.length;
  int lengthOf(int line) => to[line] - from[line];

  bool begins(int line, List<int> word) => lengthOf(line) >= word.length && _isAt(from[line], word);

  bool has(int line, List<int> word) {
    for (var i = from[line], last = to[line] - word.length; i <= last; i++) {
      if (bytes[i] == word[0] && _isAt(i, word)) return true;
    }
    return false;
  }

  bool _isAt(int at, List<int> word) {
    for (var k = 0; k < word.length; k++) {
      if (bytes[at + k] != word[k]) return false;
    }
    return true;
  }
}

/// Goes through the lines a word is in, one after the other.
class _Finds {
  _Finds(this._in, this._word) {
    next();
  }
  static const none = 0xFFFFFFFF;
  final _Lines _in;
  final Uint8List _word;
  int _at = 0;

  /// The line it was found in, or [none].
  int line = -1;

  void next() {
    final bytes = _in.bytes, word = _word, first = word[0], n = word.length;
    var next = line + 1;
    if (next >= _in.length) {
      line = none;
      return;
    }
    // On from the end of the line it was in.
    if (_at < _in.from[next]) _at = _in.from[next];
    final last = _in.to[_in.length - 1] - n;
    for (var i = _at; i <= last; i++) {
      if (bytes[i] != first) continue;
      var k = 1;
      while (k < n && bytes[i + k] == word[k]) {
        k++;
      }
      if (k < n) continue;
      // Lines lie apart by one byte that is in no word, so it is in one.
      while (_in.to[next] <= i) {
        next++;
      }
      line = next;
      _at = i + 1;
      return;
    }
    line = none;
  }
}

class _LinesBuilder {
  _LinesBuilder(this._bytes);
  Uint8List _bytes;
  Uint32List _from = Uint32List(1 << 12), _to = Uint32List(1 << 12);
  int _lines = 0, _at = 0, _start = 0;

  void mark(int from, int to) {
    if (_lines == _from.length) {
      _from = Uint32List(_lines * 2)..setAll(0, _from);
      _to = Uint32List(_lines * 2)..setAll(0, _to);
    }
    _from[_lines] = from;
    _to[_lines++] = to;
  }

  void begin() => _start = _at;

  void add(int byte) {
    if (_at == _bytes.length) _bytes = Uint8List(_at * 2)..setAll(0, _bytes);
    _bytes[_at++] = byte;
  }

  void end() {
    mark(_start, _at);
    add(10);
  }

  _Lines done() => _Lines(_at == 0 ? _bytes : Uint8List.fromList(Uint8List.sublistView(_bytes, 0, _at)),
      Uint32List.fromList(Uint32List.sublistView(_from, 0, _lines)), Uint32List.fromList(Uint32List.sublistView(_to, 0, _lines)));
}
