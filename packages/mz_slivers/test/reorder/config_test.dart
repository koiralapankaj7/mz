// Tests for lib/src/reorder/config.dart:
// MzReorderConfig (defaults, asserts, diagnostics), MzReorderMotion
// (value equality), englishAnnouncements,
// MzProxyDecorators.elevated / original, and the MzDragSourceMode
// enum.

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:flutter_test/flutter_test.dart';
import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';

import '../support/test_rows.dart';

void main() {
  group('MzReorderConfig defaults', () {
    test('exposes documented default field values', () {
      final cfg = MzReorderConfig(onReorder: (_) {});
      expect(cfg.canDrag, isNull);
      expect(cfg.allowDropInto, isFalse);
      expect(cfg.onReorderStart, isNull);
      expect(cfg.onReorderEnd, isNull);
      expect(
        cfg.longPressEnabled,
        isNull,
        reason:
            'null = platform-aware default (mobile: long-press, '
            'desktop: handle-only) — matches Flutter',
      );
      expect(cfg.proxyDecorator, isNull);
      expect(cfg.dragSourceMode, MzDragSourceMode.hidden);
      expect(cfg.dragSourceOpacity, 0.4);
      expect(cfg.dropIndicator, isNull);
      expect(cfg.motion.displaceDuringDrag, isTrue);
      expect(cfg.motion, const MzReorderMotion());
      expect(
        cfg.motion.displaceAnimationDuration,
        const Duration(milliseconds: 200),
      );
      expect(cfg.motion.autoScrollerVelocityScalar, 50);
      expect(cfg.dragBoundaryProvider, isNull);
      expect(cfg.semanticAnnouncementBuilder, isNull);
      expect(
        cfg.motion.pickupAnimationDuration,
        const Duration(milliseconds: 250),
      );
      expect(cfg.canDropTo, isNull);
      expect(cfg.rangeOf, isNull);
    });

    test('onReorder is exposed verbatim', () {
      void cb(MzReorderDrop drop) {}
      final cfg = MzReorderConfig(onReorder: cb);
      expect(cfg.onReorder, same(cb));
    });
  });

  group('longPressEnabled platform default', () {
    // Mirrors Flutter's `ReorderableListView`: mobile platforms get
    // long-press anywhere, desktop platforms require an explicit
    // drag handle. The resolution happens at the item's build time
    // via `defaultTargetPlatform` (the widgets layer's platform, so the
    // items do not depend on the material Theme).
    Future<void> pumpAndExpect(
      WidgetTester tester, {
      required TargetPlatform platform,
      required bool expectsListener,
    }) async {
      BuildContext? itemContext;
      debugDefaultTargetPlatformOverride = platform;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 600,
              child: CustomScrollView(
                slivers: [
                  MzSliver(
                    reorder: MzReorderConfig(onReorder: (_) {}),
                    delegate: testRows([
                      TestRow.item(
                        id: 'a',
                        extent: 40,
                        builder: (ctx) {
                          itemContext = ctx;
                          return const SizedBox(width: 40, height: 40);
                        },
                      ),
                    ]),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      debugDefaultTargetPlatformOverride = null;
      expect(
        _longPressWired(itemContext!),
        expectsListener,
        reason:
            'platform=$platform → long-press should '
            '${expectsListener ? "" : "NOT "}be wired',
      );
    }

    testWidgets('iOS — long-press enabled', (tester) async {
      await pumpAndExpect(
        tester,
        platform: TargetPlatform.iOS,
        expectsListener: true,
      );
    });

    testWidgets('Android — long-press enabled', (tester) async {
      await pumpAndExpect(
        tester,
        platform: TargetPlatform.android,
        expectsListener: true,
      );
    });

    testWidgets('Fuchsia — long-press enabled', (tester) async {
      await pumpAndExpect(
        tester,
        platform: TargetPlatform.fuchsia,
        expectsListener: true,
      );
    });

    testWidgets('macOS — long-press disabled (handle-only)', (tester) async {
      await pumpAndExpect(
        tester,
        platform: TargetPlatform.macOS,
        expectsListener: false,
      );
    });

    testWidgets('Linux — long-press disabled (handle-only)', (tester) async {
      await pumpAndExpect(
        tester,
        platform: TargetPlatform.linux,
        expectsListener: false,
      );
    });

    testWidgets('Windows — long-press disabled (handle-only)', (tester) async {
      await pumpAndExpect(
        tester,
        platform: TargetPlatform.windows,
        expectsListener: false,
      );
    });

    testWidgets('explicit longPressEnabled: true overrides desktop default', (
      tester,
    ) async {
      BuildContext? itemContext;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.macOS),
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 600,
              child: CustomScrollView(
                slivers: [
                  MzSliver(
                    reorder: MzReorderConfig(
                      onReorder: (_) {},
                      longPressEnabled: true,
                    ),
                    delegate: testRows([
                      TestRow.item(
                        id: 'a',
                        extent: 40,
                        builder: (ctx) {
                          itemContext = ctx;
                          return const SizedBox(width: 40, height: 40);
                        },
                      ),
                    ]),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        _longPressWired(itemContext!),
        isTrue,
        reason: 'explicit true should override macOS default',
      );
    });

    testWidgets('explicit longPressEnabled: false overrides mobile default', (
      tester,
    ) async {
      BuildContext? itemContext;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 600,
              child: CustomScrollView(
                slivers: [
                  MzSliver(
                    reorder: MzReorderConfig(
                      onReorder: (_) {},
                      longPressEnabled: false,
                    ),
                    delegate: testRows([
                      TestRow.item(
                        id: 'a',
                        extent: 40,
                        builder: (ctx) {
                          itemContext = ctx;
                          return const SizedBox(width: 40, height: 40);
                        },
                      ),
                    ]),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        _longPressWired(itemContext!),
        isFalse,
        reason: 'explicit false should override iOS default',
      );
    });
  });

  group('MzReorderConfig asserts', () {
    test('needs onReorder', () {
      expect(MzReorderConfig.new, throwsAssertionError);
    });

    test('a disabled configuration needs neither', () {
      expect(const MzReorderConfig(enabled: false).enabled, isFalse);
    });

    test('rejects out-of-range values', () {
      void onReorder(MzReorderDrop drop) {}
      expect(
        () => MzReorderConfig(onReorder: onReorder, dragSourceOpacity: 1.5),
        throwsAssertionError,
      );
      expect(
        () => MzReorderConfig(onReorder: onReorder, dragSourceOpacity: -0.1),
        throwsAssertionError,
      );
      expect(
        () => MzReorderConfig(
          onReorder: onReorder,
          motion: MzReorderMotion(autoScrollerVelocityScalar: 0),
        ),
        throwsAssertionError,
      );
    });

    // A Duration does not compare in a constant expression: the controller
    // of the list that takes the configuration checks the motion's
    // durations.
    testWidgets('a list rejects a negative duration', (tester) async {
      for (final motion in const [
        MzReorderMotion(displaceAnimationDuration: Duration(milliseconds: -1)),
        MzReorderMotion(pickupAnimationDuration: Duration(milliseconds: -1)),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: CustomScrollView(
              slivers: [
                MzSliver(
                  delegate: testRows([
                    TestRow.item(
                      id: 'a',
                      extent: 40,
                      builder: (_) => const SizedBox(height: 40),
                    ),
                  ]),
                  reorder: MzReorderConfig(onReorder: (_) {}, motion: motion),
                ),
              ],
            ),
          ),
        );
        expect(tester.takeException(), isAssertionError);
        await tester.pumpWidget(const SizedBox());
      }
      // The build that throws leaves its half-built tree undisposed.
    }, experimentalLeakTesting: LeakTesting.settings.withIgnoredAll());
  });

  group('MzReorderMotion', () {
    test('== and hashCode compare the values', () {
      const base = MzReorderMotion();
      // Not const: equal values, another instance.
      final same = MzReorderMotion(
        autoScrollerVelocityScalar: double.parse('50'),
      );
      expect(same, base);
      expect(same.hashCode, base.hashCode);
      for (final variant in [
        const MzReorderMotion(displaceDuringDrag: false),
        const MzReorderMotion(pickupAnimationDuration: Duration.zero),
        const MzReorderMotion(displaceAnimationDuration: Duration.zero),
        const MzReorderMotion(autoScrollerVelocityScalar: 1),
      ]) {
        expect(variant == base, isFalse);
      }
    });

    test('describes the values changed', () {
      expect(const MzReorderMotion().toString(), isNot(contains('Duration')));
      expect(
        const MzReorderMotion(autoScrollerVelocityScalar: 9).toString(),
        contains('autoScrollerVelocityScalar: 9.0'),
      );
    });
  });

  group('MzReorderConfig diagnostics', () {
    test('describe the callbacks set and the values changed', () {
      final description = MzReorderConfig(
        onReorder: (_) {},
        dragSourceMode: MzDragSourceMode.ghost,
      ).toString();
      expect(description, contains('callbacks: [onReorder]'));
      expect(description, isNot(contains('canDropTo')));
      expect(description, contains('dragSourceMode: ghost'));
      expect(description, isNot(contains('dragSourceOpacity')));
      expect(description, isNot(contains('motion')));
      expect(
        MzReorderConfig(
          onReorder: (_) {},
          canDropTo: (_) => true,
          allowDropInto: true,
        ).toString(),
        allOf(
          contains('callbacks: [onReorder, canDropTo]'),
          contains('drops into items'),
        ),
      );
    });
  });

  group('MzReorderConfig.englishAnnouncements', () {
    test('speaks every event, counting positions from one', () {
      const announce = MzReorderConfig.englishAnnouncements;
      expect(
        announce(MzReorderSemanticEvent.pickup, 0, null),
        'Picked up item at position 1',
      );
      expect(
        announce(MzReorderSemanticEvent.move, 0, 2),
        'Moving to position 3',
      );
      expect(
        announce(MzReorderSemanticEvent.drop, 0, 4),
        'Moved item to position 5',
      );
      expect(
        announce(MzReorderSemanticEvent.cancel, 1, null),
        'Reorder cancelled, item returned to position 2',
      );
    });
  });

  group('MzProxyDecorators', () {
    testWidgets(
      'elevated wraps the child in a PhysicalModel and animates elevation',
      (tester) async {
        const childKey = Key('elevated-child');
        final ctrl = AnimationController(
          vsync: const TestVSync(),
          duration: const Duration(milliseconds: 250),
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzProxyDecorators.elevated(
                const SizedBox(key: childKey, width: 40, height: 40),
                0,
                ctrl,
              ),
            ),
          ),
        );
        expect(find.byKey(childKey), findsOneWidget);
        final model = tester.widget<PhysicalModel>(
          find
              .ancestor(
                of: find.byKey(childKey),
                matching: find.byType(PhysicalModel),
              )
              .first,
        );
        // At t=0 → elevation 0; at t=1 → 6 (post-easeInOut transform).
        expect(model.elevation, 0);
        // Opaque: resolves the surrounding Scaffold surface.
        final surface = Theme.of(
          tester.element(find.byKey(childKey)),
        ).colorScheme.surface;
        expect(model.color, surface);
        expect(model.shadowColor, const Color(0x8A000000));

        // Advance the animation and confirm elevation rises.
        ctrl.value = 1.0;
        await tester.pump();
        final lifted = tester.widget<PhysicalModel>(
          find
              .ancestor(
                of: find.byKey(childKey),
                matching: find.byType(PhysicalModel),
              )
              .first,
        );
        expect(lifted.elevation, 6);
      },
    );

    testWidgets('original shows the child on surface-filled PhysicalModel', (
      tester,
    ) async {
      const childKey = Key('original-child');
      final ctrl = AnimationController(
        vsync: const TestVSync(),
        duration: const Duration(milliseconds: 250),
      );
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MzProxyDecorators.original(
              const SizedBox(key: childKey, width: 10, height: 10),
              3,
              ctrl,
            ),
          ),
        ),
      );
      final model = tester.widget<PhysicalModel>(
        find
            .ancestor(
              of: find.byKey(childKey),
              matching: find.byType(PhysicalModel),
            )
            .first,
      );
      expect(model.elevation, 0);
      expect(
        model.color,
        Theme.of(tester.element(find.byKey(childKey))).colorScheme.surface,
      );
      expect((model.child! as SizedBox).key, childKey);
    });

    testWidgets('transparent returns the child directly without wrapper', (
      tester,
    ) async {
      const child = SizedBox(
        key: Key('transparent-child'),
        width: 40,
        height: 40,
      );
      final ctrl = AnimationController(
        vsync: const TestVSync(),
        duration: const Duration(milliseconds: 250),
      );
      addTearDown(ctrl.dispose);

      expect(MzProxyDecorators.transparent(child, 0, ctrl), same(child));
    });

    testWidgets(
      'elevatedWith uses transparent fill and shaped shadow for borderRadius',
      (tester) async {
        const childKey = Key('rounded-child');
        final ctrl = AnimationController(
          vsync: const TestVSync(),
          duration: const Duration(milliseconds: 250),
        );
        addTearDown(ctrl.dispose);
        final radius = BorderRadius.circular(12);
        final decorator = MzProxyDecorators.elevatedWith(borderRadius: radius);

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: decorator(
              const SizedBox(key: childKey, width: 80, height: 60),
              0,
              ctrl,
            ),
          ),
        );
        final atZero = tester.widget<PhysicalModel>(
          find
              .ancestor(
                of: find.byKey(childKey),
                matching: find.byType(PhysicalModel),
              )
              .first,
        );
        expect(atZero.color, const Color(0x00000000));
        expect(atZero.borderRadius, radius);

        ctrl.value = 1.0;
        await tester.pump();
        final lifted = tester.widget<PhysicalModel>(
          find
              .ancestor(
                of: find.byKey(childKey),
                matching: find.byType(PhysicalModel),
              )
              .first,
        );
        expect(lifted.elevation, 6);
        expect(lifted.color, const Color(0x00000000));
        expect(lifted.borderRadius, radius);
      },
    );

    testWidgets('elevatedWith uses PhysicalShape when shape is given', (
      tester,
    ) async {
      const childKey = Key('shaped-child');
      final ctrl = AnimationController(
        vsync: const TestVSync(),
        duration: const Duration(milliseconds: 250),
      )..value = 1.0;
      addTearDown(ctrl.dispose);
      const shape = StadiumBorder();
      final decorator = MzProxyDecorators.elevatedWith(
        elevation: 8,
        shape: shape,
        clipBehavior: Clip.antiAlias,
      );

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: decorator(
            const SizedBox(key: childKey, width: 80, height: 60),
            0,
            ctrl,
          ),
        ),
      );
      final physical = tester.widget<PhysicalShape>(
        find
            .ancestor(
              of: find.byKey(childKey),
              matching: find.byType(PhysicalShape),
            )
            .first,
      );
      expect(physical.elevation, 8);
      expect(physical.color, const Color(0x00000000));
      expect(physical.clipBehavior, Clip.antiAlias);
      expect((physical.clipper as ShapeBorderClipper).shape, shape);
    });

    testWidgets(
      'surface resolution inspects ColoredBox, DecoratedBox, and platform '
      'brightness without Material',
      (tester) async {
        final ctrl = AnimationController(
          vsync: const TestVSync(),
          duration: const Duration(milliseconds: 250),
        );
        addTearDown(ctrl.dispose);
        const childKey = Key('surface-child');

        // ColoredBox ancestor.
        const colored = Color(0xFF224466);
        await tester.pumpWidget(
          ColoredBox(
            color: colored,
            child: MzProxyDecorators.original(
              const SizedBox(key: childKey),
              0,
              ctrl,
            ),
          ),
        );
        expect(
          tester
              .widget<PhysicalModel>(
                find
                    .ancestor(
                      of: find.byKey(childKey),
                      matching: find.byType(PhysicalModel),
                    )
                    .first,
              )
              .color,
          colored,
        );

        // DecoratedBox ancestor.
        const decorated = Color(0xFF335577);
        await tester.pumpWidget(
          DecoratedBox(
            decoration: const BoxDecoration(color: decorated),
            child: MzProxyDecorators.original(
              const SizedBox(key: childKey),
              0,
              ctrl,
            ),
          ),
        );
        expect(
          tester
              .widget<PhysicalModel>(
                find
                    .ancestor(
                      of: find.byKey(childKey),
                      matching: find.byType(PhysicalModel),
                    )
                    .first,
              )
              .color,
          decorated,
        );

        // Dark platformBrightness fallback with no opaque ancestor.
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(platformBrightness: Brightness.dark),
            child: MzProxyDecorators.original(
              const SizedBox(key: childKey),
              0,
              ctrl,
            ),
          ),
        );
        expect(
          tester
              .widget<PhysicalModel>(
                find
                    .ancestor(
                      of: find.byKey(childKey),
                      matching: find.byType(PhysicalModel),
                    )
                    .first,
              )
              .color,
          const Color(0xFF141218),
        );

        // Light platformBrightness fallback with no opaque ancestor.
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(),
            child: MzProxyDecorators.original(
              const SizedBox(key: childKey),
              0,
              ctrl,
            ),
          ),
        );
        expect(
          tester
              .widget<PhysicalModel>(
                find
                    .ancestor(
                      of: find.byKey(childKey),
                      matching: find.byType(PhysicalModel),
                    )
                    .first,
              )
              .color,
          const Color(0xFFFFFFFF),
        );
      },
    );
  });

  group('MzDragSourceMode', () {
    test('exposes hidden / ghost / original in stable order', () {
      expect(MzDragSourceMode.values, [
        MzDragSourceMode.hidden,
        MzDragSourceMode.ghost,
        MzDragSourceMode.original,
      ]);
    });
  });

  group('MzProxyDecorators surface & gradient integration', () {
    const surface = Color(0xFF123456);
    Widget host(ReorderItemProxyDecorator? decorator) => MaterialApp(
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.green,
        ).copyWith(surface: surface),
      ),
      home: Scaffold(
        body: CustomScrollView(
          slivers: [
            MzSliver(
              delegate: testIndexed(
                itemCount: 5,
                idAt: (i) => 'r$i',
                extentAt: (_) => 56,
                itemBuilder: (_, i) => Text('r$i'),
              ),
              reorder: MzReorderConfig(
                onReorder: (_) {},
                proxyDecorator: decorator,
              ),
            ),
          ],
        ),
      ),
    );

    for (final (name, decorator) in <(String, ReorderItemProxyDecorator?)>[
      ('default', null),
      ('original', MzProxyDecorators.original),
    ]) {
      testWidgets('the $name proxy is filled with the theme surface', (
        tester,
      ) async {
        await tester.pumpWidget(host(decorator));
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('r1')),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(0, 80));
        await tester.pump();
        final fill = tester.widget<PhysicalModel>(
          find
              .ancestor(
                of: find.text('r1').last,
                matching: find.byType(PhysicalModel),
              )
              .first,
        );
        expect(fill.color, surface);
        await gesture.up();
        await tester.pumpAndSettle();
      });
    }

    testWidgets('a row with a Checkbox drags with the original proxy', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                MzSliver(
                  delegate: testIndexed(
                    itemCount: 5,
                    idAt: (i) => 'r$i',
                    extentAt: (_) => 56,
                    itemBuilder: (_, i) => CheckboxListTile(
                      value: i.isEven,
                      onChanged: (_) {},
                      title: Text('r$i'),
                    ),
                  ),
                  reorder: MzReorderConfig(
                    onReorder: (_) {},
                    proxyDecorator: MzProxyDecorators.original,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('r1')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(0, 120));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('r1'), findsWidgets);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Material widgets (CheckboxListTile + InkWell) drag cleanly with '
      'transparent proxy even when the source row scrolls offscreen',
      (tester) async {
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                controller: scroll,
                scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
                slivers: [
                  MzSliver(
                    addAutomaticKeepAlives: false,
                    delegate: testIndexed(
                      itemCount: 40,
                      idAt: (i) => 'm$i',
                      extentAt: (_) => 60,
                      itemBuilder: (_, i) => InkWell(
                        onTap: () {},
                        child: CheckboxListTile(
                          value: i.isEven,
                          onChanged: (_) {},
                          title: Text('m$i'),
                        ),
                      ),
                    ),
                    reorder: MzReorderConfig(
                      onReorder: (_) {},
                      proxyDecorator: MzProxyDecorators.transparent,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('m0')),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(0, 60));
        await tester.pump();
        expect(tester.takeException(), isNull);
        // Scroll the source row completely out of the viewport & cacheExtent.
        scroll.jumpTo(1200);
        await tester.pump();
        await gesture.moveBy(const Offset(0, 20));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('m0'), findsOneWidget);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'elevated proxy wraps section gradient surface in DecoratedBox',
      (tester) async {
        const grad = LinearGradient(colors: [Colors.indigo, Colors.teal]);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  MzSliver(
                    delegate: MzSliverChildBuilderDelegate(
                      builder: (_, i) => SizedBox(
                        key: ValueKey('g$i'),
                        height: 50,
                        child: Row(
                          children: [
                            MzDragHandle(
                              key: ValueKey('gh$i'),
                              child: const SizedBox(width: 24, height: 50),
                            ),
                            Text('g$i'),
                          ],
                        ),
                      ),
                      childCount: 4,
                      itemExtent: 50,
                      itemKindBuilder: (i) => i == 0
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                    ),
                    sectionDecoration: const MzSectionDecoration(
                      decoration: BoxDecoration(gradient: grad),
                    ),
                    reorder: MzReorderConfig(
                      longPressEnabled: false,
                      onReorder: (_) {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        final g = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('gh1'))),
        );
        await g.moveBy(const Offset(0, 25));
        await tester.pump();
        final decorated = tester.widgetList<DecoratedBox>(
          find.byType(DecoratedBox),
        );
        expect(
          decorated.any(
            (d) =>
                d.decoration is BoxDecoration &&
                (d.decoration as BoxDecoration).gradient == grad,
          ),
          isTrue,
        );
        await g.up();
        await tester.pumpAndSettle();
      },
    );
  });

  group('copyWith', () {
    test('MzReorderMotion.copyWith preserves and replaces all fields', () {
      const base = MzReorderMotion(
        displaceDuringDrag: false,
        pickupAnimationDuration: Duration(milliseconds: 120),
        displaceAnimationDuration: Duration(milliseconds: 150),
        dropIntoHoverDuration: Duration(milliseconds: 300),
        autoScrollerVelocityScalar: 25,
      );
      expect(base.copyWith(), base);
      expect(base.copyWith().hashCode, base.hashCode);

      final updated = base.copyWith(
        displaceDuringDrag: true,
        pickupAnimationDuration: const Duration(milliseconds: 220),
        displaceAnimationDuration: const Duration(milliseconds: 180),
        dropIntoHoverDuration: const Duration(milliseconds: 450),
        autoScrollerVelocityScalar: 80,
      );
      expect(updated.displaceDuringDrag, isTrue);
      expect(
        updated.pickupAnimationDuration,
        const Duration(milliseconds: 220),
      );
      expect(
        updated.displaceAnimationDuration,
        const Duration(milliseconds: 180),
      );
      expect(updated.dropIntoHoverDuration, const Duration(milliseconds: 450));
      expect(updated.autoScrollerVelocityScalar, 80);

      expect(
        () => base.copyWith(autoScrollerVelocityScalar: 0),
        throwsAssertionError,
      );
    });

    test('MzReorderConfig.copyWith preserves and replaces all fields', () {
      void onReorderA(MzReorderDrop _) {}
      void onReorderB(MzReorderDrop _) {}
      void onStartA(int _) {}
      void onStartB(int _) {}
      void onUpdateA(MzReorderDrop _) {}
      void onUpdateB(MzReorderDrop _) {}
      void onEndA(MzReorderEnd _) {}
      void onEndB(MzReorderEnd _) {}
      bool canDragA(int _) => true;
      bool canDragB(int _) => false;
      bool canDropA(MzReorderDrop _) => true;
      bool canDropB(MzReorderDrop _) => false;
      bool canMoveA(int _, int _) => true;
      bool canMoveB(int _, int _) => false;
      void onHoverA(int _) {}
      void onHoverB(int _) {}
      (int, int)? rangeA(int _) => (0, 2);
      (int, int)? rangeB(int _) => (1, 3);
      List<int> dragSetA(int i) => [i];
      List<int> dragSetB(int i) => [i, i + 1];
      MzDropIndicator? sectionIndA(MzSectionInfo _) =>
          const MzSectionDropIndicator();
      MzDropIndicator? sectionIndB(MzSectionInfo _) => null;
      DragBoundaryDelegate<Rect>? boundaryA(BuildContext _) => null;
      DragBoundaryDelegate<Rect>? boundaryB(BuildContext _) => null;
      String? announceA(MzReorderSemanticEvent _, int _, int? _) => 'a';
      String? announceB(MzReorderSemanticEvent _, int _, int? _) => 'b';

      final base = MzReorderConfig(
        onReorder: onReorderA,
        onReorderStart: onStartA,
        onReorderUpdate: onUpdateA,
        onReorderEnd: onEndA,
        canDrag: canDragA,
        canDropTo: canDropA,
        canMoveTo: canMoveA,
        allowDropInto: true,
        onDropIntoHover: onHoverA,
        rangeOf: rangeA,
        dragSetOf: dragSetA,
        headerDragMovesSection: false,
        longPressEnabled: true,
        proxyDecorator: MzProxyDecorators.original,
        dragSourceMode: MzDragSourceMode.ghost,
        dragSourceOpacity: 0.6,
        dropIndicator: const MzLineDropIndicator(),
        sectionDropIndicator: sectionIndA,
        dragBoundaryProvider: boundaryA,
        semanticAnnouncementBuilder: announceA,
        semanticActionsOnChild: true,
        motion: const MzReorderMotion(displaceDuringDrag: false),
      );

      final copy = base.copyWith();
      expect(copy.enabled, base.enabled);
      expect(copy.onReorder, same(onReorderA));
      expect(copy.onReorderStart, same(onStartA));
      expect(copy.onReorderUpdate, same(onUpdateA));
      expect(copy.onReorderEnd, same(onEndA));
      expect(copy.canDrag, same(canDragA));
      expect(copy.canDropTo, same(canDropA));
      expect(copy.canMoveTo, same(canMoveA));
      expect(copy.allowDropInto, isTrue);
      expect(copy.onDropIntoHover, same(onHoverA));
      expect(copy.rangeOf, same(rangeA));
      expect(copy.dragSetOf, same(dragSetA));
      expect(copy.headerDragMovesSection, isFalse);
      expect(copy.longPressEnabled, isTrue);
      expect(copy.proxyDecorator, same(MzProxyDecorators.original));
      expect(copy.dragSourceMode, MzDragSourceMode.ghost);
      expect(copy.dragSourceOpacity, 0.6);
      expect(copy.dropIndicator, const MzLineDropIndicator());
      expect(copy.sectionDropIndicator, same(sectionIndA));
      expect(copy.dragBoundaryProvider, same(boundaryA));
      expect(copy.semanticAnnouncementBuilder, same(announceA));
      expect(copy.semanticActionsOnChild, isTrue);
      expect(copy.motion, const MzReorderMotion(displaceDuringDrag: false));

      final disabled = base.copyWith(enabled: false);
      expect(disabled.enabled, isFalse);
      expect(disabled.onReorder, same(onReorderA));

      final replaced = base.copyWith(
        enabled: false,
        onReorder: onReorderB,
        onReorderStart: onStartB,
        onReorderUpdate: onUpdateB,
        onReorderEnd: onEndB,
        canDrag: canDragB,
        canDropTo: canDropB,
        canMoveTo: canMoveB,
        allowDropInto: false,
        onDropIntoHover: onHoverB,
        rangeOf: rangeB,
        dragSetOf: dragSetB,
        headerDragMovesSection: true,
        longPressEnabled: false,
        proxyDecorator: MzProxyDecorators.transparent,
        dragSourceMode: MzDragSourceMode.original,
        dragSourceOpacity: 0.25,
        dropIndicator: const MzHighlightDropIndicator(),
        sectionDropIndicator: sectionIndB,
        dragBoundaryProvider: boundaryB,
        semanticAnnouncementBuilder: announceB,
        semanticActionsOnChild: false,
        motion: const MzReorderMotion(autoScrollerVelocityScalar: 75),
      );
      expect(replaced.enabled, isFalse);
      expect(replaced.onReorder, same(onReorderB));
      expect(replaced.onReorderStart, same(onStartB));
      expect(replaced.onReorderUpdate, same(onUpdateB));
      expect(replaced.onReorderEnd, same(onEndB));
      expect(replaced.canDrag, same(canDragB));
      expect(replaced.canDropTo, same(canDropB));
      expect(replaced.canMoveTo, same(canMoveB));
      expect(replaced.allowDropInto, isFalse);
      expect(replaced.onDropIntoHover, same(onHoverB));
      expect(replaced.rangeOf, same(rangeB));
      expect(replaced.dragSetOf, same(dragSetB));
      expect(replaced.headerDragMovesSection, isTrue);
      expect(replaced.longPressEnabled, isFalse);
      expect(replaced.proxyDecorator, same(MzProxyDecorators.transparent));
      expect(replaced.dragSourceMode, MzDragSourceMode.original);
      expect(replaced.dragSourceOpacity, 0.25);
      expect(replaced.dropIndicator, const MzHighlightDropIndicator());
      expect(replaced.sectionDropIndicator, same(sectionIndB));
      expect(replaced.dragBoundaryProvider, same(boundaryB));
      expect(replaced.semanticAnnouncementBuilder, same(announceB));
      expect(replaced.semanticActionsOnChild, isFalse);
      expect(
        replaced.motion,
        const MzReorderMotion(autoScrollerVelocityScalar: 75),
      );
    });
  });
}

/// Whether the item [context] builds in (its content's context) takes
/// pointers for a long press: its box is opaque.
bool _longPressWired(BuildContext context) {
  final box = context.findRenderObject();
  // ignore: invalid_use_of_protected_member, test reads the hit behavior.
  return box is RenderBox && box.hitTestSelf(Offset.zero);
}
