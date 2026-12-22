import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/domain/services/span_cache.dart';

typedef _Bill = ({String id, DateTime at, String state});

void main() {
  final now = DateTime(2026, 12, 22, 18);
  DateTime day(int d, [int month = 12]) => DateTime(2026, month, d);

  late List<_Bill> store;
  late List<(DateTime, DateTime)> reads;
  late bool online;
  late SpanCache<_Bill> cache;

  setUp(() {
    store = [for (var d = 1; d <= 22; d++) (id: 'b$d', at: day(d).add(const Duration(hours: 12)), state: 'live')];
    reads = [];
    online = true;
    cache = SpanCache(
      now: () => now,
      idOf: (b) => b.id,
      dateOf: (b) => b.at,
      read: (from, to) async {
        reads.add((from, to));
        return (
          items: online ? store.where((b) => !b.at.isBefore(from) && b.at.isBefore(to)).toList() : <_Bill>[],
          fromServer: online,
        );
      },
    );
  });

  test('a stretch already read is not read again, and a wider one reads only what is missing', () async {
    expect(await cache.ensure(day(10), day(12)), isTrue);
    expect(cache.between(day(10), day(12)).map((b) => b.id), ['b11', 'b10'], reason: 'newest first');
    await cache.ensure(day(10), day(12));
    expect(reads, hasLength(1));

    await cache.ensure(day(8), day(15));
    expect(reads.skip(1), [(day(8), day(10)), (day(12), day(15))]);
    expect(cache.between(day(8), day(15)), hasLength(7));
    await cache.ensure(day(9), day(14));
    expect(reads, hasLength(3), reason: 'all of it is known now');
  });

  test('the last hour is always read again: another device may be a little behind', () async {
    await cache.ensure(day(22), day(23));
    await cache.ensure(day(22), day(23));
    expect(reads, [(day(22), day(23)), (DateTime(2026, 12, 22, 17), day(23))]);
  });

  test('read while offline: shown, but not trusted', () async {
    online = false;
    expect(await cache.ensure(day(1), day(5)), isFalse);
    online = true;
    expect(await cache.ensure(day(1), day(5)), isTrue);
    expect(cache.between(day(1), day(5)), hasLength(4));
    expect(reads, hasLength(2));
  });

  test('what arrives live replaces what was read; refresh reads that stretch again', () async {
    await cache.ensure(day(1), day(20));
    cache.put([(id: 'b3', at: day(3).add(const Duration(hours: 12)), state: 'cancelled')]);
    expect(cache.between(day(3), day(4)).single.state, 'cancelled');

    cache.forget(day(5), day(7));
    expect(cache.missing(day(1), day(20)), [(from: day(5), to: day(7))]);
    await cache.ensure(day(1), day(20));
    expect(reads.last, (day(5), day(7)));
    expect(cache.missing(day(1), day(20)), isEmpty);
  });

  test('a failed read is not remembered as done', () async {
    var fail = true;
    final flaky = SpanCache<_Bill>(
      now: () => now,
      idOf: (b) => b.id,
      dateOf: (b) => b.at,
      read: (from, to) async => fail ? throw StateError('offline') : (items: store, fromServer: true),
    );
    await expectLater(flaky.ensure(day(1), day(5)), throwsStateError);
    fail = false;
    expect(await flaky.ensure(day(1), day(5)), isTrue);
    expect(flaky.between(day(1), day(5)), hasLength(4));
  });
}
