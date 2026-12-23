import 'dart:ui' as ui;

import 'package:flutter/material.dart' as m;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';
import 'package:mz_hierarchy/src/viewport.dart';

/// A person of the charts under test.
class Person {
  const Person(this.id, [this.boss]);

  final String id;
  final String? boss;
}

/// One root, [teams] reports and [members] people under each of them.
List<Person> org(int teams, [int members = 0]) => <Person>[
  const Person('root'),
  for (var i = 0; i < teams; i++) ...<Person>[
    Person('c$i', 'root'),
    for (var j = 0; j < members; j++) Person('c${i}_$j', 'c$i'),
  ],
];

Widget host(WidgetBuilder builder) => m.MaterialApp(
  home: m.Material(child: Builder(builder: builder)),
);

/// The key of the toggle in the card of person [id].
ValueKey<String> toggleOf(String id) => ValueKey<String>('toggle-$id');

Widget personCard(BuildContext context, Person p, MzHierarchyNodeInfo info) =>
    ColoredBox(
      color: const Color(0xFFFFFFFF),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(p.id)),
          if (info.onToggleExpand != null)
            MzHierarchyExpandToggle(
              info: info,
              child: ColoredBox(
                key: toggleOf(p.id),
                color: const Color(0xFFCCCCCC),
                child: const SizedBox(width: 40, height: 40),
              ),
            ),
        ],
      ),
    );

/// The layout that the chart on screen shows.
MzHierarchyLayoutResult shownLayout(WidgetTester tester) =>
    tester.widget<MzHierarchyViewport>(find.byType(MzHierarchyViewport)).layout;

/// Where the center of the person with [key] is in the viewport.
Offset positionOf(MzHierarchyController controller, String key) =>
    controller.worldToViewport(controller.nodeRectOf(key)!.center);

/// Everything of [layout] that a user can see.
String describeLayout(MzHierarchyLayoutResult layout) => <Object?>[
  for (final n in layout.nodes)
    (
      n.key,
      n.parentKey,
      n.itemIndex,
      (n.x, n.y, n.width, n.height),
      n.isExpanded,
      n.isAssistant,
      n.descendantCount,
    ),
  for (final e in layout.edges) (e.fromIndex, e.toIndex, e.kind),
].join('\n');

/// Shows [chart] and returns a function that changes app state and has the
/// chart rebuilt with the next frame.
Future<void Function(VoidCallback change)> pumpChart(
  WidgetTester tester,
  Widget Function() chart,
) async {
  late StateSetter rebuild;
  await tester.pumpWidget(
    host(
      (_) => StatefulBuilder(
        builder: (_, setState) {
          rebuild = setState;
          return chart();
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (VoidCallback change) => rebuild(change);
}

/// The color on screen at [position] inside the [RepaintBoundary] [boundary].
Future<Color> paintedColorAt(
  WidgetTester tester,
  GlobalKey boundary,
  Offset position,
) async => (await tester.runAsync(() async {
  final render =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await render.toImage();
  final bytes = (await image.toByteData(
    format: ui.ImageByteFormat.rawStraightRgba,
  ))!;
  final pixel = position.dy.round() * image.width + position.dx.round();
  image.dispose();
  final rgba = bytes.getUint32(pixel * 4);
  return Color(rgba >> 8 | (rgba & 0xFF) << 24);
}))!;
