import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuskha_pms/presentation/widgets/sleeper.dart';

final _stock = StateProvider<int>((ref) => 10);

class _Section extends ConsumerStatefulWidget {
  const _Section(this.name, this.built);
  final String name;
  final List<String> built;

  @override
  ConsumerState<_Section> createState() => _SectionState();
}

class _SectionState extends ConsumerState<_Section> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) {
    widget.built.add(widget.name);
    return Column(children: [
      Text('${widget.name}: ${ref.watch(_stock)}, tapped $_taps'),
      Consumer(builder: (_, ref, _) {
        widget.built.add('${widget.name} inside');
        return Text('${widget.name} has ${ref.watch(_stock)}');
      }),
      Text('${widget.name} sees ${MediaQuery.textScalerOf(context).scale(10).round()}, moves ${TickerMode.valuesOf(context).enabled}'),
      TextField(key: ValueKey('field ${widget.name}')),
      TextButton(onPressed: () => setState(() => _taps++), child: Text('tap ${widget.name}')),
    ]);
  }
}

void main() {
  late List<String> built;
  final app = GlobalKey<ScaffoldState>();
  Widget shell(int open, {double text = 1}) => ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
              child: Scaffold(
                key: app,
                body: IndexedStack(index: open, children: [
                  for (var i = 0; i < 2; i++)
                    Sleeper(awake: i == open, child: TickerMode(enabled: i == open, child: _Section('section $i', built))),
                ]),
              ),
            ),
          ),
        ),
      );
  setUp(() => built = []);

  testWidgets('out of sight nothing is built again; seen again it is up to date at once', (tester) async {
    await tester.pumpWidget(shell(0));
    await tester.enterText(find.byKey(const ValueKey('field section 0')), 'typed');
    await tester.pumpWidget(shell(1));
    final shop = ProviderScope.containerOf(tester.element(find.text('tap section 1')));
    built.clear();
    for (final n in [9, 8, 7]) {
      shop.read(_stock.notifier).state = n;
      await tester.pump();
      expect(find.text('section 1: $n, tapped 0'), findsOneWidget);
      expect(find.text('section 1 has $n'), findsOneWidget);
    }
    expect(built.toSet(), {'section 1', 'section 1 inside'}, reason: 'only what is open');

    await tester.pumpWidget(shell(0));
    expect(find.text('section 0: 7, tapped 0'), findsOneWidget, reason: 'in the first frame');
    expect(find.text('section 0 has 7'), findsOneWidget);
    expect(find.text('typed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('awake it builds as ever: by itself, from outside, many times in one frame', (tester) async {
    await tester.pumpWidget(shell(0));
    await tester.tap(find.text('tap section 0'));
    await tester.tap(find.text('tap section 0'));
    await tester.pump();
    expect(find.text('section 0: 10, tapped 2'), findsOneWidget);
    await tester.pumpWidget(shell(0, text: 2));
    expect(find.text('section 0 sees 20, moves true'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('it hears that it goes out of sight before it sleeps', (tester) async {
    await tester.pumpWidget(shell(0));
    await tester.pumpWidget(shell(1));
    expect(find.text('section 0 sees 10, moves false', skipOffstage: false), findsOneWidget);
    // Another text size meanwhile waits until it is seen.
    await tester.pumpWidget(shell(1, text: 2));
    expect(find.text('section 1 sees 20, moves true'), findsOneWidget);
    await tester.pumpWidget(shell(0, text: 2));
    expect(find.text('section 0 sees 20, moves true'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('taken away in its sleep, with something waiting, it leaves nothing behind', (tester) async {
    await tester.pumpWidget(shell(0));
    await tester.pumpWidget(shell(1));
    ProviderScope.containerOf(tester.element(find.text('tap section 1'))).read(_stock.notifier).state = 3;
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
