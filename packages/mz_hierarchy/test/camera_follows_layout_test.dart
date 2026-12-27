import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

import 'support/fuzz_seeds.dart';
import 'support/org_chart.dart';

const _red = Color(0xFFFF0000);
const _screen = Rect.fromLTWH(0, 0, 800, 600);

MzHierarchyView<Person> _chart(
  List<Person> people,
  MzHierarchyController controller, {
  Set<String>? expanded,
  MzHierarchyToggleExpandCallback? onToggle,
  MzHierarchyNodeBuilder<Person> card = personCard,
  MzHierarchyOrientation orientation = MzHierarchyOrientation.topDown,
}) => MzHierarchyView<Person>(
  items: people,
  keyOf: (p) => p.id,
  parentKeyOf: (p) => p.boss,
  controller: controller,
  expandedKeys: expanded,
  onToggleExpand: onToggle,
  nodeBuilder: card,
  orientation: orientation,
);

/// Puts the person with [key] at the top of the screen, in its middle.
Future<void> _lookAt(
  WidgetTester tester,
  MzHierarchyController controller,
  String key,
) async {
  controller.setTransform(
    panOffset:
        const Offset(400, 200) -
        controller.nodeRectOf(key)!.center * controller.zoomScale,
  );
  await tester.pumpAndSettle();
}

bool _anybodyOnScreen(MzHierarchyController controller, Iterable<String> keys) {
  for (final key in keys) {
    final rect = controller.nodeRectOf(key);
    if (rect == null) continue;
    final onScreen = Rect.fromPoints(
      controller.worldToViewport(rect.topLeft),
      controller.worldToViewport(rect.bottomRight),
    );
    if (onScreen.overlaps(_screen)) return true;
  }
  return false;
}

void main() {
  late MzHierarchyController controller;

  setUp(() {
    controller = MzHierarchyController();
    addTearDown(controller.dispose);
  });

  testWidgets('A button of the app that collapses a person leaves the card '
      'where it is painted, hit and read', (tester) async {
    final boundary = GlobalKey();
    var expanded = <String>{'root', 'c0', 'c1', 'c2'};
    late void Function(VoidCallback) update;
    final people = org(3, 20);
    update = await pumpChart(
      tester,
      () => RepaintBoundary(
        key: boundary,
        child: _chart(
          people,
          controller,
          expanded: expanded,
          card: (_, p, _) => GestureDetector(
            onTap: () => update(
              () => expanded = expanded.contains(p.id)
                  ? (<String>{...expanded}..remove(p.id))
                  : <String>{...expanded, p.id},
            ),
            child: ColoredBox(
              color: p.id == 'c2' ? _red : const Color(0xFFFFFFFF),
              child: Text(p.id),
            ),
          ),
        ),
      ),
    );
    await _lookAt(tester, controller, 'c2');

    for (final isExpanded in <bool>[false, true]) {
      await tester.tapAt(const Offset(400, 200));
      await tester.pumpAndSettle();

      expect(expanded.contains('c2'), isExpanded);
      expect(positionOf(controller, 'c2'), const Offset(400, 200));
      expect(
        await paintedColorAt(tester, boundary, const Offset(400, 200)),
        _red,
      );
      expect(tester.getCenter(find.text('c2')).dx, closeTo(400, 100));
      final node = find.semantics.byLabel('c2').evaluate().single;
      var onScreen = node.rect;
      for (SemanticsNode? n = node; n != null; n = n.parent) {
        if (n.transform case final transform?) {
          onScreen = MatrixUtils.transformRect(transform, onScreen);
        }
      }
      expect(
        onScreen.center / tester.view.devicePixelRatio,
        within(distance: 1, from: const Offset(400, 200)),
      );
    }
  });

  for (final controlled in <bool>[false, true]) {
    final mode = controlled ? 'controlled' : 'uncontrolled';

    testWidgets('A person toggled while the camera flies to somebody, $mode, '
        'does not divert it', (tester) async {
      final people = org(3, 20);
      var expanded = <String>{'root', 'c0', 'c1', 'c2'};
      late void Function(VoidCallback) update;
      update = await pumpChart(
        tester,
        () => _chart(
          people,
          controller,
          expanded: controlled ? expanded : null,
          onToggle: (key, next) => update(
            () => expanded = next
                ? <String>{...expanded, key}
                : (<String>{...expanded}..remove(key)),
          ),
        ),
      );
      for (final target in <String>['c2', 'c1']) {
        await _lookAt(tester, controller, 'c2');
        var arrived = false;
        final flight = controller
            .centerOn(target)
            .whenComplete(() => arrived = true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        final before = positionOf(controller, 'c2');

        await tester.tapAt(tester.getCenter(find.byKey(toggleOf('c2'))));
        await tester.pump();
        expect(
          positionOf(controller, 'c2'),
          within(distance: 1, from: before),
          reason: 'no jump',
        );
        expect(arrived, isFalse);

        await tester.pumpAndSettle();
        await flight;
        expect(
          positionOf(controller, target),
          within(distance: 0.01, from: const Offset(400, 300)),
        );
      }
    });
  }

  testWidgets('A fit started with an expand shows what was expanded', (
    tester,
  ) async {
    final people = org(3, 5);
    var expanded = <String>{'root'};
    final update = await pumpChart(
      tester,
      () => _chart(people, controller, expanded: expanded),
    );

    final flight = controller.fitToScreen();
    update(() => expanded = <String>{'root', 'c0', 'c1', 'c2'});
    await tester.pumpAndSettle();
    await flight;

    final content = controller.contentBounds;
    expect(content.width, greaterThan(3000));
    final onScreen = Rect.fromPoints(
      controller.worldToViewport(content.topLeft),
      controller.worldToViewport(content.bottomRight),
    );
    expect(_screen.intersect(onScreen), onScreen);
  });

  testWidgets('A fit that needs less than the smallest zoom flies there from '
      'closer by', (tester) async {
    await pumpChart(tester, () => _chart(org(3, 20), controller));
    controller.setTransform(zoomScale: 1);
    controller.fitToScreen().ignore();
    await tester.pumpAndSettle();

    expect(controller.zoomScale, lessThan(controller.minScale));
    final content = controller.contentBounds;
    final onScreen = Rect.fromPoints(
      controller.worldToViewport(content.topLeft),
      controller.worldToViewport(content.bottomRight),
    );
    expect(_screen.intersect(onScreen), onScreen);
  });

  testWidgets('A toggle that the app refuses has no effect on the next one', (
    tester,
  ) async {
    final people = org(3, 20);
    var expanded = <String>{'root', 'c0', 'c1', 'c2'};
    final update = await pumpChart(
      tester,
      () => _chart(people, controller, expanded: expanded, onToggle: (_, _) {}),
    );
    await _lookAt(tester, controller, 'c2');
    await tester.tap(find.byKey(toggleOf('c2')));
    await tester.pumpAndSettle();
    await _lookAt(tester, controller, 'root');

    update(() => expanded = <String>{'root'});
    await tester.pumpAndSettle();
    expect(positionOf(controller, 'root'), const Offset(400, 200));
  });

  testWidgets('Collapsing everything shows the team of who was in view', (
    tester,
  ) async {
    final people = org(3, 20);
    var expanded = <String>{'root', 'c0', 'c1', 'c2'};
    final update = await pumpChart(
      tester,
      () => _chart(people, controller, expanded: expanded),
    );
    await _lookAt(tester, controller, 'c2_0');

    update(() => expanded = <String>{'root'});
    await tester.pumpAndSettle();
    expect(positionOf(controller, 'c2'), const Offset(400, 200));
  });

  testWidgets('Expanding one person instead of another keeps the expanded one '
      'in place', (tester) async {
    final people = org(3, 4);
    var expanded = <String>{'root', 'c1'};
    final update = await pumpChart(
      tester,
      () => _chart(people, controller, expanded: expanded),
    );
    controller.setTransform(zoomScale: 0.5);
    await _lookAt(tester, controller, 'c1');
    final before = positionOf(controller, 'c2');
    expect(_screen.contains(before), isTrue);

    update(() => expanded = <String>{'root', 'c2'});
    await tester.pumpAndSettle();
    expect(positionOf(controller, 'c2'), before);
  });

  testWidgets('New reports of somebody else do not move who is in view', (
    tester,
  ) async {
    var people = org(3, 20);
    final update = await pumpChart(tester, () => _chart(people, controller));
    await _lookAt(tester, controller, 'c2');

    update(
      () => people = <Person>[
        ...people,
        for (var i = 0; i < 10; i++) Person('new$i', 'c0'),
      ],
    );
    await tester.pumpAndSettle();
    expect(positionOf(controller, 'c2'), const Offset(400, 200));
  });

  for (final gone in <String>['c0', 'c5', 'c39']) {
    testWidgets('Who is next to $gone stays when $gone leaves', (tester) async {
      var people = org(40, 2);
      final update = await pumpChart(tester, () => _chart(people, controller));
      await controller.centerOn(gone, duration: Duration.zero);
      await tester.pumpAndSettle();

      Set<String> inTeams() => <String>{
        for (final p in people)
          if (p.boss == 'root' && _anybodyOnScreen(controller, [p.id])) p.id,
      };
      final before = <String, Offset>{
        for (final id in inTeams().difference({gone}))
          id: positionOf(controller, id),
      };
      expect(before, isNotEmpty);

      update(
        () => people = [
          for (final p in people)
            if (p.id != gone && p.boss != gone) p,
        ],
      );
      await tester.pumpAndSettle();

      expect(
        before.keys.where(
          (id) => (positionOf(controller, id) - before[id]!).distance < 0.01,
        ),
        isNotEmpty,
        reason: 'one of $before is where it was',
      );
      expect(_anybodyOnScreen(controller, before.keys), isTrue);
    });
  }

  testWidgets('A right-to-left chart opened again is where it was left', (
    tester,
  ) async {
    final people = org(3, 5);
    Widget page() => host(
      (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: _chart(people, controller),
      ),
    );
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    await _lookAt(tester, controller, 'c0');

    await tester.pumpWidget(host((_) => const SizedBox()));
    expect(controller.contentBounds, Rect.zero);
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(positionOf(controller, 'c0'), const Offset(400, 200));
  });

  testWidgets('Two charts on one controller move the camera once', (
    tester,
  ) async {
    final people = org(3, 20);
    var expanded = <String>{'root', 'c0', 'c1', 'c2'};
    final update = await pumpChart(
      tester,
      () => Row(
        children: <Widget>[
          for (var i = 0; i < 2; i++)
            Expanded(child: _chart(people, controller, expanded: expanded)),
        ],
      ),
    );
    await _lookAt(tester, controller, 'c2');

    update(() => expanded = <String>{'root', 'c0', 'c1'});
    await tester.pumpAndSettle();
    expect(positionOf(controller, 'c2'), const Offset(400, 200));
  });

  for (final seed in fuzzSeeds(30)) {
    testWidgets('Random changes keep who is in view on screen, seed $seed', (
      tester,
    ) async {
      final random = math.Random(seed);
      var people = org(4, 6);
      var expanded = <String>{for (final p in people) p.id};
      var orientation = MzHierarchyOrientation.topDown;
      final update = await pumpChart(
        tester,
        () => _chart(
          people,
          controller,
          expanded: expanded,
          orientation: orientation,
        ),
      );
      List<String> shown() => <String>[
        for (final node in shownLayout(tester).nodes) node.key,
      ];
      String oneOf(List<String> keys) => keys[random.nextInt(keys.length)];

      for (var step = 0; step < 20; step++) {
        final where = 'step $step';
        controller.setTransform(zoomScale: 0.4 + random.nextDouble() * 1.5);
        await _lookAt(tester, controller, oneOf(shown()));

        // The camera rests, or it is on its way to somebody or to everybody.
        final target = random.nextInt(3) == 0 ? oneOf(shown()) : null;
        final fits = target == null && random.nextBool();
        if (target != null) controller.centerOn(target).ignore();
        if (fits) controller.fitToScreen().ignore();
        await tester.pump();
        await tester.pump(Duration(milliseconds: random.nextInt(200)));

        final before = <String, Offset>{
          for (final key in shown())
            if (_anybodyOnScreen(controller, <String>[key]))
              key: positionOf(controller, key),
        };
        final bosses = <String>[
          for (final key in before.keys)
            if (shownLayout(tester).nodeForKey(key)!.hasChildren) key,
        ];
        final toggled = bosses.isNotEmpty && random.nextBool()
            ? oneOf(bosses)
            : null;
        update(() {
          if (toggled != null) {
            expanded = Set<String>.of(expanded);
            if (!expanded.remove(toggled)) expanded.add(toggled);
            return;
          }
          switch (random.nextInt(4)) {
            case 0:
              expanded = <String>{
                for (final p in people)
                  if (random.nextBool()) p.id,
              };
            case 1:
              people = <Person>[
                for (var i = 0; i < 5; i++) Person('n$step-$i', oneOf(shown())),
                ...people,
              ];
            case 2:
              final leaver = people.last.id;
              people = <Person>[
                for (final p in people)
                  if (p.id != leaver && p.boss != leaver) p,
              ];
            case 3:
              orientation = MzHierarchyOrientation.values[random.nextInt(3)];
          }
        });
        await tester.pump();

        if (toggled != null) {
          expect(
            positionOf(controller, toggled),
            within(distance: 0.01, from: before[toggled]!),
            reason: '$where, toggled $toggled',
          );
        } else if (before.isNotEmpty) {
          expect(_anybodyOnScreen(controller, shown()), isTrue, reason: where);
        }

        await tester.pumpAndSettle();
        if (target != null && controller.nodeRectOf(target) != null) {
          expect(
            positionOf(controller, target),
            within(distance: 0.01, from: const Offset(400, 300)),
            reason: '$where, flew to $target',
          );
        }
        if (fits) {
          final content = controller.contentBounds;
          expect(
            _screen.contains(controller.worldToViewport(content.topLeft)) &&
                _screen.contains(
                  controller.worldToViewport(content.bottomRight),
                ),
            isTrue,
            reason: '$where, fit',
          );
        }
      }
    });
  }
}
