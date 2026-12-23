import 'package:flutter/material.dart' as m;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_hierarchy/mz_hierarchy.dart';

class _Emp {
  const _Emp(this.id, [this.boss]);

  final String id;
  final String? boss;
}

List<_Emp> _org(int kids, [int grand = 0]) => <_Emp>[
  const _Emp('root'),
  for (var i = 0; i < kids; i++) ...<_Emp>[
    _Emp('c$i', 'root'),
    for (var j = 0; j < grand; j++) _Emp('c${i}_$j', 'c$i'),
  ],
];

Widget _app(Widget child) => m.MaterialApp(home: m.Material(child: child));

Widget _card(BuildContext context, _Emp emp, MzHierarchyNodeInfo info) =>
    ColoredBox(
      color: const Color(0xFFFFFFFF),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(emp.id)),
          if (info.onToggleExpand != null)
            MzHierarchyExpandToggle(
              info: info,
              child: SizedBox(
                key: ValueKey<String>('t-${emp.id}'),
                width: 40,
                height: 40,
              ),
            ),
        ],
      ),
    );

MzHierarchyView<_Emp> _view(
  List<_Emp> items, {
  Key? key,
  MzHierarchyController? controller,
  MzHierarchyNodeBuilder<_Emp>? builder,
  void Function(_Emp, MzHierarchyNodeInfo)? onTap,
  bool pan = true,
  bool zoom = true,
  Set<String>? expanded,
  MzHierarchyToggleExpandCallback? onToggleExpand,
  Set<String> selected = const <String>{},
  int? depth,
  FocusNode? focusNode,
  double minScale = 0.1,
}) => MzHierarchyView<_Emp>(
  key: key,
  items: items,
  keyOf: (e) => e.id,
  parentKeyOf: (e) => e.boss,
  nodeBuilder: builder ?? _card,
  controller: controller,
  onNodeTap: onTap,
  panEnabled: pan,
  zoomEnabled: zoom,
  expandedKeys: expanded,
  onToggleExpand: onToggleExpand,
  selectedKeys: selected,
  initialExpandDepth: depth,
  focusNode: focusNode,
  minScale: minScale,
);

Future<Color> _readPixel(WidgetTester tester, GlobalKey key, Offset p) async {
  late Color color;
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    try {
      final data = (await image.toByteData())!;
      final offset = (p.dy.toInt() * image.width + p.dx.toInt()) * 4;
      color = Color.fromARGB(
        data.getUint8(offset + 3),
        data.getUint8(offset),
        data.getUint8(offset + 1),
        data.getUint8(offset + 2),
      );
    } finally {
      image.dispose();
    }
  });
  return color;
}

class _StripePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final black = Paint()..color = const Color(0xFF000000);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFFFFFFF),
    );
    for (var x = 0.0; x < size.width; x += 2) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 1, size.height), black);
    }
  }

  @override
  bool shouldRepaint(_StripePainter oldDelegate) => false;
}

void main() {
  group('QA audit 2026-12-22 regressions', () {
    testWidgets('CLH-23: collapsing/expanding anchors toggled node on screen', (
      tester,
    ) async {
      final ctrl = MzHierarchyController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(_app(_view(_org(3, 20), controller: ctrl)));
      await tester.pumpAndSettle();

      ctrl.setTransform(
        panOffset: Offset(400 - ctrl.nodeRectOf('c2')!.center.dx, 100),
      );
      await tester.pumpAndSettle();

      final before = tester.getCenter(find.text('c2'));
      final togglePos = tester.getCenter(
        find.byKey(const ValueKey<String>('t-c2')),
      );
      await tester.tapAt(togglePos);
      await tester.pumpAndSettle();

      final rectAfterCollapse = ctrl.nodeRectOf('c2')!;
      final afterCollapse = ctrl.worldToViewport(rectAfterCollapse.center);
      expect((afterCollapse.dx - before.dx).abs(), lessThan(50));
      expect((afterCollapse.dy - before.dy).abs(), lessThan(50));
      expect(find.text('c2'), findsOneWidget);

      // Re-expanding also keeps c2 anchored on screen.
      await tester.tapAt(
        tester.getCenter(find.byKey(const ValueKey<String>('t-c2'))),
      );
      await tester.pumpAndSettle();
      final afterExpand = ctrl.worldToViewport(ctrl.nodeRectOf('c2')!.center);
      expect((afterExpand.dx - before.dx).abs(), lessThan(50));
    });

    testWidgets(
      'CLH-23: controlled expand/collapse also anchors toggled node',
      (tester) async {
        final ctrl = MzHierarchyController();
        addTearDown(ctrl.dispose);
        final items = _org(3, 20);
        var expanded = <String>{'root', 'c0', 'c1', 'c2'};

        late StateSetter setHostState;
        await tester.pumpWidget(
          _app(
            StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return _view(
                  items,
                  controller: ctrl,
                  expanded: expanded,
                  onToggleExpand: (key, next) {
                    setHostState(() {
                      expanded = Set<String>.of(expanded);
                      if (next) {
                        expanded.add(key);
                      } else {
                        expanded.remove(key);
                      }
                    });
                  },
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        ctrl.setTransform(
          panOffset: Offset(400 - ctrl.nodeRectOf('c2')!.center.dx, 100),
        );
        await tester.pumpAndSettle();

        final before = tester.getCenter(find.text('c2'));
        await tester.tapAt(
          tester.getCenter(find.byKey(const ValueKey<String>('t-c2'))),
        );
        await tester.pumpAndSettle();

        final after = ctrl.worldToViewport(ctrl.nodeRectOf('c2')!.center);
        expect((after.dx - before.dx).abs(), lessThan(50));
      },
    );

    testWidgets('CLH-24: cards mount live while a drag is still in progress', (
      tester,
    ) async {
      await tester.pumpWidget(_app(_view(_org(40))));
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(const Offset(400, 500));
      for (var i = 0; i < 60; i++) {
        await gesture.moveBy(const Offset(-20, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump(const Duration(seconds: 1));

      final viewportSize = tester
          .renderObject<RenderBox>(find.byType(MzHierarchyView<_Emp>))
          .size;
      int visibleChildCardCount() => find
          .byWidgetPredicate((w) => w is Text && (w.data ?? '').startsWith('c'))
          .evaluate()
          .map((e) => tester.getRect(find.byElementPredicate((x) => x == e)))
          .where((r) => r.overlaps(Offset.zero & viewportSize))
          .length;

      final during = visibleChildCardCount();
      await gesture.up();
      await tester.pumpAndSettle();
      final after = visibleChildCardCount();

      expect(during, greaterThan(0));
      expect(during, after);
    });

    testWidgets(
      'CLH-25: pan drag preserves full 3x DPR sharpness without blurring',
      (tester) async {
        tester.view.devicePixelRatio = 3;
        tester.view.physicalSize = const Size(1200, 2400);
        addTearDown(tester.view.reset);

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          _app(
            RepaintBoundary(
              key: boundaryKey,
              child: _view(
                _org(3),
                builder: (c, e, i) => CustomPaint(painter: _StripePainter()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        Future<List<int>> captureBytes() async {
          late List<int> bytes;
          await tester.runAsync(() async {
            final boundary =
                boundaryKey.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await boundary.toImage(pixelRatio: 3);
            try {
              bytes = (await image.toByteData())!.buffer.asUint8List();
            } finally {
              image.dispose();
            }
          });
          return bytes;
        }

        int countSharpEdges(List<int> bytes) {
          var edges = 0;
          for (var i = 4; i < bytes.length; i += 4) {
            if ((bytes[i] - bytes[i - 4]).abs() > 200) edges++;
          }
          return edges;
        }

        final atRest = countSharpEdges(await captureBytes());
        final gesture = await tester.startGesture(const Offset(200, 700));
        await gesture.moveBy(const Offset(0, 30));
        await tester.pump();
        await gesture.moveBy(const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 16));
        final duringDrag = countSharpEdges(await captureBytes());
        await gesture.up();
        await tester.pumpAndSettle();

        expect(atRest, greaterThan(0));
        expect(duringDrag, greaterThan(atRest * 0.9));
      },
    );

    testWidgets('CLH-25: card state updates repaint live during a drag', (
      tester,
    ) async {
      final colorNotifier = ValueNotifier<Color>(const Color(0xFFFF0000));
      final boundaryKey = GlobalKey();
      final ctrl = MzHierarchyController();
      addTearDown(() {
        colorNotifier.dispose();
        ctrl.dispose();
      });

      await tester.pumpWidget(
        _app(
          RepaintBoundary(
            key: boundaryKey,
            child: _view(
              _org(2),
              controller: ctrl,
              builder: (c, e, i) => ValueListenableBuilder<Color>(
                valueListenable: colorNotifier,
                builder: (_, color, _) => ColoredBox(color: color),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Offset rootScreenCenter() =>
          ctrl.worldToViewport(ctrl.nodeRectOf('root')!.center);

      expect(
        await _readPixel(tester, boundaryKey, rootScreenCenter()),
        const Color(0xFFFF0000),
      );

      final gesture = await tester.startGesture(const Offset(400, 500));
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 16));

      colorNotifier.value = const Color(0xFF00FF00);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(seconds: 1));

      final during = await _readPixel(tester, boundaryKey, rootScreenCenter());
      await gesture.up();
      await tester.pumpAndSettle();

      expect(during, const Color(0xFF00FF00));
    });

    testWidgets(
      'CLH-26: chart does not steal 0, -, =, arrows, Space, Enter from '
      'TextField inside a card',
      (tester) async {
        final textCtrl = m.TextEditingController();
        final ctrl = MzHierarchyController();
        addTearDown(() {
          textCtrl.dispose();
          ctrl.dispose();
        });

        await tester.pumpWidget(
          _app(
            _view(
              _org(2),
              controller: ctrl,
              builder: (c, e, i) => e.id == 'root'
                  ? m.TextField(controller: textCtrl)
                  : _card(c, e, i),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // First focus a card so _internalFocusedKey is non-null, then focus
        // the TextField inside 'root'.
        await tester.tap(find.text('c0'));
        await tester.pump();
        await tester.tap(find.byType(m.TextField));
        await tester.pumpAndSettle();

        final zoomBefore = ctrl.zoomScale;
        final handled = <String, bool>{};
        for (final key in <LogicalKeyboardKey>[
          LogicalKeyboardKey.digit1,
          LogicalKeyboardKey.digit0,
          LogicalKeyboardKey.minus,
          LogicalKeyboardKey.equal,
          LogicalKeyboardKey.space,
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.arrowLeft,
        ]) {
          handled[key.keyLabel] = await tester.sendKeyEvent(
            key,
            platform: 'macos',
          );
          await tester.pumpAndSettle();
        }

        expect(handled['0'], isFalse);
        expect(handled['-'], isFalse);
        expect(handled['='], isFalse);
        expect(handled[' '], isFalse);
        expect(handled['Enter'], isFalse);
        expect(ctrl.zoomScale, zoomBefore);
      },
    );

    testWidgets(
      'CLH-27: swapping controller immediately provides current layout',
      (tester) async {
        final a = MzHierarchyController();
        final b = MzHierarchyController();
        addTearDown(() {
          a.dispose();
          b.dispose();
        });
        final items = _org(5);

        await tester.pumpWidget(_app(_view(items, controller: a)));
        await tester.pumpAndSettle();
        expect(a.contentBounds.isEmpty, isFalse);

        await tester.pumpWidget(_app(_view(items, controller: b)));
        await tester.pumpAndSettle();
        expect(b.isAttached, isTrue);
        expect(b.contentBounds.isEmpty, isFalse);
        expect(b.nodeRectOf('root'), isNotNull);
      },
    );

    testWidgets(
      'CLH-28: controller recovers after view dispose mid-drag and after '
      'pan/zoom disabled mid-drag',
      (tester) async {
        final ctrl = MzHierarchyController();
        addTearDown(ctrl.dispose);
        final items = _org(60);

        // Case 1: Dispose view mid-drag, then re-attach to a new view.
        await tester.pumpWidget(_app(_view(items, controller: ctrl)));
        await tester.pumpAndSettle();
        final g1 = await tester.startGesture(const Offset(400, 500));
        await g1.moveBy(const Offset(-40, 0));
        await tester.pump();
        await g1.moveBy(const Offset(-40, 0));
        await tester.pump();

        await tester.pumpWidget(_app(const SizedBox()));
        await g1.up();
        await tester.pumpAndSettle();
        expect(ctrl.isInteracting, isFalse);

        await tester.pumpWidget(_app(_view(items, controller: ctrl)));
        await tester.pumpAndSettle();
        ctrl.panBy(const Offset(-3000, 0));
        await tester.pumpAndSettle();

        final visibleTexts = find
            .byWidgetPredicate((w) => w is Text)
            .evaluate()
            .where(
              (e) => tester
                  .getRect(find.byElementPredicate((x) => x == e))
                  .overlaps(const Rect.fromLTWH(0, 0, 800, 600)),
            );
        expect(visibleTexts, isNotEmpty);

        // Case 2: Disable pan + zoom mid-drag.
        final g2 = await tester.startGesture(const Offset(400, 500));
        await g2.moveBy(const Offset(-40, 0));
        await tester.pump();
        await g2.moveBy(const Offset(-40, 0));
        await tester.pump();

        await tester.pumpWidget(
          _app(_view(items, controller: ctrl, pan: false, zoom: false)),
        );
        await g2.up();
        await tester.pumpAndSettle();
        expect(ctrl.isInteracting, isFalse);
      },
    );

    testWidgets(
      'CLH-29 / PERF-4: 50 long matrix edges do not freeze first frame',
      (tester) async {
        final items = _org(1000);
        final sw = Stopwatch()..start();

        // Warm up JIT.
        await tester.pumpWidget(
          _app(
            MzHierarchyView<_Emp>(
              key: const ValueKey<String>('warm1'),
              items: items,
              keyOf: (e) => e.id,
              parentKeyOf: (e) => e.boss,
              nodeBuilder: _card,
            ),
          ),
        );
        await tester.pumpWidget(
          _app(
            MzHierarchyView<_Emp>(
              key: const ValueKey<String>('warm2'),
              items: items,
              keyOf: (e) => e.id,
              parentKeyOf: (e) => e.boss,
              nodeBuilder: _card,
            ),
          ),
        );

        sw.reset();
        await tester.pumpWidget(
          _app(
            MzHierarchyView<_Emp>(
              key: const ValueKey<String>('plain'),
              items: items,
              keyOf: (e) => e.id,
              parentKeyOf: (e) => e.boss,
              nodeBuilder: _card,
            ),
          ),
        );
        final plainMs = sw.elapsedMilliseconds;

        sw.reset();
        await tester.pumpWidget(
          _app(
            MzHierarchyView<_Emp>(
              key: const ValueKey<String>('matrix'),
              items: items,
              keyOf: (e) => e.id,
              parentKeyOf: (e) => e.boss,
              secondaryParentKeysOf: (e) =>
                  e.id != 'root' && int.parse(e.id.substring(1)) < 50
                  ? const <String>['c999']
                  : const <String>[],
              nodeBuilder: _card,
            ),
          ),
        );
        final matrixMs = sw.elapsedMilliseconds;

        expect(matrixMs, lessThan(plainMs * 5 + 50));
      },
    );

    testWidgets(
      'CLH-30: taps and node semantics continue working below lodThreshold',
      (tester) async {
        final handle = tester.ensureSemantics();
        final ctrl = MzHierarchyController();
        addTearDown(ctrl.dispose);
        final taps = <String>[];
        try {
          await tester.pumpWidget(
            _app(
              _view(
                _org(4),
                controller: ctrl,
                onTap: (e, _) => taps.add(e.id),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.semantics.byLabel(RegExp('root')).evaluate(),
            isNotEmpty,
            reason: 'control at zoom 1.0',
          );

          await ctrl.fitToScreen(maxFitScale: 0.25, duration: Duration.zero);
          await tester.pumpAndSettle();
          expect(ctrl.isLodActive, isTrue);
          expect(ctrl.zoomScale, closeTo(0.25, 1e-6));

          // Semantics exist for visible nodes below lodThreshold.
          expect(
            find.semantics.byLabel(RegExp('root')).evaluate(),
            isNotEmpty,
            reason: 'node semantics must exist in LOD mode',
          );

          // Tapping a node in LOD mode invokes onNodeTap.
          await tester.tapAt(
            ctrl.worldToViewport(ctrl.nodeRectOf('root')!.center),
          );
          await tester.pumpAndSettle();
          expect(taps, <String>['root']);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets('CLH-31: fitToScreen fits wide 60-sibling chart cleanly', (
      tester,
    ) async {
      final ctrl = MzHierarchyController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(_app(_view(_org(60), controller: ctrl)));
      await tester.pumpAndSettle();

      await ctrl.fitToScreen(duration: Duration.zero);
      await tester.pump();

      final screenRect = Rect.fromPoints(
        ctrl.worldToViewport(ctrl.contentBounds.topLeft),
        ctrl.worldToViewport(ctrl.contentBounds.bottomRight),
      );
      expect(screenRect.width, lessThanOrEqualTo(ctrl.viewportSize.width));
      expect(screenRect.height, lessThanOrEqualTo(ctrl.viewportSize.height));

      // Opt-out allowBelowMinScale: false strictly respects minScale.
      await ctrl.fitToScreen(
        allowBelowMinScale: false,
        duration: Duration.zero,
      );
      await tester.pump();
      expect(ctrl.zoomScale, closeTo(ctrl.minScale, 1e-6));
    });

    testWidgets(
      'CLH-32: new manager starts expanded in expand-all mode after one toggle',
      (tester) async {
        final items = _org(2, 2);
        await tester.pumpWidget(_app(_view(items)));
        await tester.pumpAndSettle();

        // Collapse c0.
        await tester.tapAt(
          tester.getCenter(find.byKey(const ValueKey<String>('t-c0'))),
        );
        await tester.pumpAndSettle();
        expect(find.text('c0_0'), findsNothing);

        // Promote former leaf c1_0 to a manager by adding a report under it.
        await tester.pumpWidget(
          _app(_view(<_Emp>[...items, const _Emp('new', 'c1_0')])),
        );
        await tester.pumpAndSettle();

        expect(find.text('new'), findsOneWidget);
        expect(find.text('c0_0'), findsNothing);
      },
    );

    testWidgets(
      'CLH-33: parent rebuild with inline callbacks or .indexed does not '
      're-run full O(N) layout',
      (tester) async {
        var keyCalls = 0;
        final items = _org(100, 99);

        Widget buildDefault(Set<String> selected) => _app(
          MzHierarchyView<_Emp>(
            items: items,
            keyOf: (e) {
              keyCalls++;
              return e.id;
            },
            parentKeyOf: (e) => e.boss,
            isAssistant: (e) => false,
            nodeSizeBuilder: (e) => const Size(200, 88),
            secondaryParentKeysOf: (e) => const <String>[],
            nodeBuilder: _card,
            selectedKeys: selected,
          ),
        );

        await tester.pumpWidget(buildDefault(const <String>{}));
        await tester.pumpAndSettle();
        keyCalls = 0;

        await tester.pumpWidget(buildDefault(const <String>{'c1'}));
        await tester.pump();
        expect(keyCalls, lessThan(500));

        // Same guarantee for MzHierarchyView.indexed on selection updates.
        Widget buildIndexed(Set<String> selected) => _app(
          MzHierarchyView<_Emp>.indexed(
            itemCount: items.length,
            itemAt: (i) => items[i],
            keyOf: (e) {
              keyCalls++;
              return e.id;
            },
            parentKeyOf: (e) => e.boss,
            nodeBuilder: _card,
            selectedKeys: selected,
          ),
        );

        await tester.pumpWidget(buildIndexed(const <String>{}));
        await tester.pumpAndSettle();
        keyCalls = 0;

        await tester.pumpWidget(buildIndexed(const <String>{'c1'}));
        await tester.pump();
        expect(keyCalls, lessThan(500));
      },
    );

    test('API-13: MzHierarchyView.indexed rejects non-positive nodeSize', () {
      expect(
        () => MzHierarchyView<String>.indexed(
          itemCount: 1,
          itemAt: (i) => 'a',
          keyOf: (x) => x,
          parentKeyOf: (x) => null,
          nodeSize: const Size(-5, 0),
          nodeBuilder: (a, b, c) => const SizedBox(),
        ),
        throwsAssertionError,
      );
      expect(
        () => MzHierarchyView<String>.indexed(
          itemCount: 1,
          itemAt: (i) => 'a',
          keyOf: (x) => x,
          parentKeyOf: (x) => null,
          nodeSize: const Size(100, -1),
          nodeBuilder: (a, b, c) => const SizedBox(),
        ),
        throwsAssertionError,
      );
    });

    testWidgets(
      'CLH-34: two views sharing a controller stay attached when one closes',
      (tester) async {
        final ctrl = MzHierarchyController();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          _app(
            Row(
              children: <Widget>[
                Expanded(child: _view(_org(3), controller: ctrl)),
                Expanded(child: _view(_org(3), controller: ctrl)),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Close second view; first view must keep controller attached.
        await tester.pumpWidget(
          _app(
            Row(
              children: <Widget>[
                Expanded(child: _view(_org(3), controller: ctrl)),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        final future = ctrl.zoomTo(2);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(ctrl.isAttached, isTrue);
        await tester.pumpAndSettle();
        await future;
        expect(ctrl.zoomScale, closeTo(2.0, 1e-6));
      },
    );
  });
}
