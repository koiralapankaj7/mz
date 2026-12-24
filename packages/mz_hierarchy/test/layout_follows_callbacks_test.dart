import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

import 'support/fuzz_seeds.dart';
import 'support/org_chart.dart';

MzHierarchyView<Person> _chart(
  List<Person> people, {
  MzHierarchyController? controller,
  String? Function(Person)? boss,
  Size Function(Person)? size,
  bool Function(Person)? assistant,
  Iterable<String> Function(Person)? dottedBosses,
  Set<String>? expanded,
  Object? version,
}) => MzHierarchyView<Person>(
  items: people,
  keyOf: (p) => p.id,
  parentKeyOf: boss ?? (p) => p.boss,
  nodeBuilder: personCard,
  controller: controller,
  nodeSizeBuilder: size,
  isAssistant: assistant,
  secondaryParentKeysOf: dottedBosses,
  expandedKeys: expanded,
  dataVersion: version,
);

void main() {
  group('A rebuild applies what the callbacks answer now:', () {
    testWidgets('sizes', (tester) async {
      final people = org(3);
      var height = 80.0;
      final update = await pumpChart(
        tester,
        () => _chart(people, size: (_) => Size(200, height)),
      );
      expect(shownLayout(tester).nodeForKey('c1')!.height, 80);

      update(() => height = 160);
      await tester.pumpAndSettle();
      expect(shownLayout(tester).nodeForKey('c1')!.height, 160);
    });

    testWidgets('sizes from a callback that stays the same object', (
      tester,
    ) async {
      final people = org(3);
      var height = 80.0;
      Size size(Person _) => Size(200, height);
      final update = await pumpChart(tester, () => _chart(people, size: size));

      update(() => height = 160);
      await tester.pumpAndSettle();
      expect(shownLayout(tester).nodeForKey('c1')!.height, 160);
    });

    testWidgets('dotted lines', (tester) async {
      final people = org(3);
      var on = false;
      final update = await pumpChart(
        tester,
        () => _chart(
          people,
          dottedBosses: (p) => <String>[if (on && p.id == 'c0') 'c2'],
        ),
      );
      Iterable<MzHierarchyEdge> dotted() => shownLayout(
        tester,
      ).edges.where((e) => e.kind == MzHierarchyEdgeKind.secondary);
      expect(dotted(), isEmpty);

      update(() => on = true);
      await tester.pumpAndSettle();
      expect(dotted(), hasLength(1));
      update(() => on = false);
      await tester.pumpAndSettle();
      expect(dotted(), isEmpty);
    });

    testWidgets('assistants', (tester) async {
      final people = org(3);
      var on = false;
      final update = await pumpChart(
        tester,
        () => _chart(people, assistant: (p) => on && p.id == 'c0'),
      );

      update(() => on = true);
      await tester.pumpAndSettle();
      expect(shownLayout(tester).nodeForKey('c0')!.isAssistant, isTrue);
    });

    testWidgets('bosses', (tester) async {
      final people = org(3, 1);
      var reorganized = false;
      final update = await pumpChart(
        tester,
        () => _chart(
          people,
          boss: (p) => reorganized && p.id == 'c0_0' ? 'c2' : p.boss,
        ),
      );

      update(() => reorganized = true);
      await tester.pumpAndSettle();
      expect(shownLayout(tester).parentOf('c0_0'), 'c2');
    });

    testWidgets('people of an indexed store', (tester) async {
      var people = <Person>[...org(3), const Person('x', 'c0')];
      final update = await pumpChart(
        tester,
        () => MzHierarchyView<Person>.indexed(
          itemCount: people.length,
          itemAt: (i) => people[i],
          keyOf: (p) => p.id,
          parentKeyOf: (p) => p.boss,
          nodeBuilder: personCard,
        ),
      );

      update(() => people = <Person>[...org(3), const Person('x', 'c2')]);
      await tester.pumpAndSettle();
      expect(shownLayout(tester).parentOf('x'), 'c2');

      update(() => people = <Person>[...org(3), const Person('y', 'c2')]);
      await tester.pumpAndSettle();
      expect(shownLayout(tester).nodeForKey('x'), isNull);
      expect(shownLayout(tester).nodeForKey('y'), isNotNull);
    });

    testWidgets('expanded keys in a set that the app changes in place', (
      tester,
    ) async {
      final people = org(3, 1);
      final expanded = <String>{'root', 'c0'};
      final update = await pumpChart(
        tester,
        () => _chart(people, expanded: expanded),
      );
      expect(shownLayout(tester).nodeForKey('c0_0'), isNotNull);

      update(() => expanded.remove('c0'));
      await tester.pumpAndSettle();
      expect(shownLayout(tester).nodeForKey('c0_0'), isNull);
    });

    testWidgets('colors of the boxes below the LOD threshold', (tester) async {
      final controller = MzHierarchyController();
      addTearDown(controller.dispose);
      const blue = Color(0xFF0000FF);
      const red = Color(0xFFFF0000);
      final people = org(4);
      final boundary = GlobalKey();
      var color = blue;
      late StateSetter rebuild;
      await tester.pumpWidget(
        host(
          (_) => RepaintBoundary(
            key: boundary,
            child: StatefulBuilder(
              builder: (_, setState) {
                rebuild = setState;
                return MzHierarchyView<Person>(
                  items: people,
                  keyOf: (p) => p.id,
                  parentKeyOf: (p) => p.boss,
                  nodeBuilder: personCard,
                  controller: controller,
                  lodColorBuilder: (_, _) => color,
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await controller.fitToScreen(maxFitScale: .25, duration: Duration.zero);
      await tester.pumpAndSettle();

      Future<Color> colorOfRoot() =>
          paintedColorAt(tester, boundary, positionOf(controller, 'root'));

      final drag = await tester.startGesture(const Offset(100, 500));
      for (var i = 0; i < 4; i++) {
        await drag.moveBy(const Offset(12, 0));
        await tester.pump();
      }
      expect(await colorOfRoot(), blue);

      rebuild(() => color = red);
      await tester.pump();
      await drag.moveBy(const Offset(12, 0));
      await tester.pump();
      expect(controller.isInteracting, isTrue);
      expect(await colorOfRoot(), red);

      await drag.up();
      await tester.pumpAndSettle();
      rebuild(() => color = blue);
      await tester.pumpAndSettle();
      expect(await colorOfRoot(), blue, reason: 'at rest');
    });
  });

  testWidgets('A rebuild that changes no answer keeps the layout', (
    tester,
  ) async {
    var people = org(3, 2);
    var version = 0;
    final expanded = <String>{'root', 'c0', 'c1'};
    final update = await pumpChart(
      tester,
      () => _chart(
        people,
        size: (p) => Size(p.id == 'c1' ? 240 : 200, 88),
        assistant: (p) => p.id == 'c2',
        dottedBosses: (p) => <String>[if (p.id == 'c0_0') 'c1'],
        expanded: Set<String>.of(expanded),
        version: version,
      ),
    );
    final layout = shownLayout(tester);

    update(() {});
    await tester.pumpAndSettle();
    expect(shownLayout(tester), same(layout));

    update(
      () => people = <Person>[for (final p in people) Person(p.id, p.boss)],
    );
    await tester.pumpAndSettle();
    expect(shownLayout(tester), same(layout), reason: 'equal new people');

    update(() => expanded.add('nobody'));
    await tester.pumpAndSettle();
    expect(shownLayout(tester), same(layout), reason: 'a key of nobody');

    update(() => version++);
    await tester.pumpAndSettle();
    expect(shownLayout(tester), isNot(same(layout)), reason: 'forced');
  });

  for (final seed in fuzzSeeds(30)) {
    testWidgets('Random app state shows the layout made from scratch, '
        'seed $seed', (tester) async {
      final random = math.Random(seed);
      var people = org(3, 2);
      final bosses = <String, String?>{};
      final tall = <String>{};
      final assistants = <String>{};
      final dotted = <String, List<String>>{};
      final expanded = <String>{for (final p in people) p.id};
      var orientation = MzHierarchyOrientation.topDown;
      var nextId = 0;

      String anyone() => people[random.nextInt(people.length)].id;
      String? bossOf(Person p) =>
          bosses.containsKey(p.id) ? bosses[p.id] : p.boss;
      Size sizeOf(Person p) => Size(200, tall.contains(p.id) ? 160 : 88);
      bool isAssistant(Person p) => assistants.contains(p.id);
      List<String> dottedOf(Person p) => dotted[p.id] ?? const <String>[];

      final update = await pumpChart(
        tester,
        () => MzHierarchyView<Person>.indexed(
          itemCount: people.length,
          itemAt: (i) => people[i],
          keyOf: (p) => p.id,
          parentKeyOf: bossOf,
          nodeSizeBuilder: sizeOf,
          isAssistant: isAssistant,
          secondaryParentKeysOf: dottedOf,
          expandedKeys: expanded,
          orientation: orientation,
          nodeBuilder: personCard,
        ),
      );

      void toggle(Set<String> keys) {
        final key = anyone();
        if (!keys.remove(key)) keys.add(key);
      }

      for (var step = 0; step < 25; step++) {
        update(() {
          switch (random.nextInt(10)) {
            case 0:
              bosses[anyone()] = random.nextInt(4) == 0 ? null : anyone();
            case 1:
              toggle(tall);
            case 2:
              toggle(assistants);
            case 3:
              dotted[anyone()] = <String>[anyone(), if (step.isEven) anyone()];
            case 4 || 5:
              toggle(expanded);
            case 6:
              people = <Person>[...people, Person('n${nextId++}', anyone())];
            case 7 when people.length > 3:
              people = List<Person>.of(people)
                ..removeAt(random.nextInt(people.length));
            case 8:
              people = List<Person>.of(people)..shuffle(random);
            case 9:
              orientation = MzHierarchyOrientation.values[random.nextInt(3)];
          }
        });
        await tester.pumpAndSettle();

        final after = shownLayout(tester);
        final expected = MzHierarchyLayoutEngine.compute<Person>(
          itemCount: people.length,
          itemAt: (i) => people[i],
          keyOf: (p) => p.id,
          parentKeyOf: bossOf,
          sizeOf: (p) => (sizeOf(p).width, sizeOf(p).height),
          isAssistant: isAssistant,
          secondaryParentKeysOf: dottedOf,
          expandedKeys: expanded,
          config: MzHierarchyLayoutConfig(orientation: orientation),
        );
        final where = 'step $step';
        expect(describeLayout(after), describeLayout(expected), reason: where);

        update(() {});
        await tester.pumpAndSettle();
        expect(shownLayout(tester), same(after), reason: where);
      }
    });
  }
}
