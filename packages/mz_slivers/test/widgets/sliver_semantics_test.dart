import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/widgets/sliver_semantics.dart'
    show
        MzSliverSemanticsSlot,
        mzApplySliverSemanticsProperties,
        mzMergeSliverSemanticsProperties;

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Localizations(
    locale: const Locale('en'),
    delegates: const [DefaultWidgetsLocalizations.delegate],
    child: MediaQuery(
      data: const MediaQueryData(size: Size(400, 600)),
      child: child,
    ),
  ),
);

Widget _scrollView(Widget sliver) => _host(CustomScrollView(slivers: [sliver]));

void main() {
  group('MzSliverSemanticTarget', () {
    test('equality, hashCode, and toString', () {
      const v1 = MzSliverViewTarget(scopeId: 'feed');
      const v2 = MzSliverViewTarget(scopeId: 'feed');
      const v3 = MzSliverViewTarget(scopeId: 'other');
      expect(v1, equals(v2));
      expect(v1.hashCode, equals(v2.hashCode));
      expect(v1, isNot(equals(v3)));
      expect(v1.toString(), contains('feed'));

      const h1 = MzSliverDragHandleTarget(
        scopeId: 'feed',
        index: 2,
        itemKey: ValueKey('k2'),
      );
      const h2 = MzSliverDragHandleTarget(
        scopeId: 'feed',
        index: 2,
        itemKey: ValueKey('k2'),
      );
      const h3 = MzSliverDragHandleTarget(
        scopeId: 'feed',
        index: 3,
        itemKey: ValueKey('k2'),
      );
      expect(h1, equals(h2));
      expect(h1.hashCode, equals(h2.hashCode));
      expect(h1, isNot(equals(h3)));
      expect(h1.toString(), contains('index: 2'));
      expect(h1.toString(), contains('k2'));
    });
  });

  group('MzSliverSemanticsResolver', () {
    test('default constructor, identifiers shorthand, and disabled', () {
      const full = MzSliverSemanticsResolver(_sampleFullResolver);
      const view = MzSliverViewTarget(scopeId: 'inbox');
      final props = full.resolve(view);
      expect(props?.identifier, 'sliver.inbox');
      expect(props?.label, 'Inbox list');

      const ids = MzSliverSemanticsResolver.identifiers(_sampleIdResolver);
      final idProps = ids.resolve(
        const MzSliverDragHandleTarget(scopeId: 'inbox', index: 4),
      );
      expect(idProps?.identifier, 'inbox.drag.4');
      expect(idProps?.label, isNull);
      expect(ids.resolve(const MzSliverViewTarget()), isNull);

      expect(MzSliverSemanticsResolver.disabled.isDisabled, isTrue);
      expect(MzSliverSemanticsResolver.disabled.resolve(view), isNull);
    });

    test('merge handles target-level fallback and field-level precedence', () {
      var parentCalls = 0;
      const actionA = CustomSemanticsAction(label: 'A');
      const actionB = CustomSemanticsAction(label: 'B');
      const actionC = CustomSemanticsAction(label: 'C');
      void fnA1() {}
      void fnB1() {}
      void fnB2() {}
      void fnC2() {}

      final parent = MzSliverSemanticsResolver((target) {
        parentCalls++;
        return switch (target) {
          MzSliverViewTarget() => SemanticsProperties(
            identifier: 'root.view',
            label: 'Root View',
            hint: 'Root Hint',
            tooltip: 'Root Tip',
            enabled: true,
            customSemanticsActions: {actionA: fnA1, actionB: fnB1},
          ),
          MzSliverDragHandleTarget(:final index) => SemanticsProperties(
            identifier: 'root.drag.$index',
            hint: 'Drag item $index',
          ),
        };
      });

      final child = MzSliverSemanticsResolver(
        (target) => switch (target) {
          MzSliverViewTarget() => SemanticsProperties(
            identifier: 'child.view',
            hint: 'Child Hint',
            customSemanticsActions: {actionB: fnB2, actionC: fnC2},
          ),
          MzSliverDragHandleTarget() => null,
        },
      );

      final merged = MzSliverSemanticsResolver.merge(parent, child)!;
      final viewProps = merged.resolve(const MzSliverViewTarget())!;
      expect(viewProps.identifier, 'child.view');
      expect(viewProps.label, 'Root View');
      expect(viewProps.hint, 'Child Hint');
      expect(viewProps.tooltip, 'Root Tip');
      expect(viewProps.enabled, isTrue);
      expect(viewProps.customSemanticsActions, {
        actionA: fnA1,
        actionB: fnB2,
        actionC: fnC2,
      });

      // Child returned null -> falls back to parent.
      final handleProps = merged.resolve(
        const MzSliverDragHandleTarget(index: 1),
      )!;
      expect(handleProps.identifier, 'root.drag.1');
      expect(handleProps.hint, 'Drag item 1');

      // .disabled short-circuits completely without invoking parent.
      parentCalls = 0;
      final optedOut = MzSliverSemanticsResolver.merge(
        parent,
        MzSliverSemanticsResolver.disabled,
      )!;
      expect(optedOut.isDisabled, isTrue);
      expect(optedOut.resolve(const MzSliverViewTarget()), isNull);
      expect(parentCalls, 0);

      // Merging over .disabled allows an explicit opt-back-in.
      final reEnabled = MzSliverSemanticsResolver.merge(
        MzSliverSemanticsResolver.disabled,
        child,
      )!;
      expect(
        reEnabled.resolve(const MzSliverViewTarget())?.identifier,
        'child.view',
      );
      expect(MzSliverSemanticsResolver.merge(parent, null), same(parent));
    });

    test(
      'field-level merge handles attributed vs plain strings and validation',
      () {
        const parent = SemanticsProperties(
          label: 'Plain',
          value: '10',
          hint: 'Parent hint',
          link: true,
          validationResult: SemanticsValidationResult.invalid,
          hintOverrides: SemanticsHintOverrides(
            onTapHint: 'parent tap',
            onLongPressHint: 'parent press',
          ),
        );
        final child = SemanticsProperties(
          attributedLabel: AttributedString('Rich'),
          hintOverrides: const SemanticsHintOverrides(onTapHint: 'child tap'),
        );
        final merged = mzMergeSliverSemanticsProperties(parent, child);
        expect(merged.label, isNull);
        expect(merged.attributedLabel?.string, 'Rich');
        expect(merged.value, '10');
        expect(merged.hint, 'Parent hint');
        expect(merged.validationResult, SemanticsValidationResult.invalid);
        expect(merged.hintOverrides?.onTapHint, 'child tap');
        expect(merged.hintOverrides?.onLongPressHint, 'parent press');
      },
    );

    test(
      'mzApplySliverSemanticsProperties overlays without wiping built-ins',
      () {
        const existingAction = CustomSemanticsAction(label: 'Move up');
        const addedAction = CustomSemanticsAction(label: 'Inspect');
        final config = SemanticsConfiguration()
          ..isSemanticBoundary = true
          ..explicitChildNodes = true
          ..label = 'Built-in'
          ..textDirection = TextDirection.ltr
          ..customSemanticsActions = {existingAction: () {}};

        mzApplySliverSemanticsProperties(
          config,
          SemanticsProperties(
            identifier: 'item.0',
            hint: 'Extra hint',
            tooltip: 'Tip',
            liveRegion: true,
            headingLevel: 2,
            validationResult: SemanticsValidationResult.valid,
            customSemanticsActions: {addedAction: () {}},
          ),
          textDirection: TextDirection.ltr,
          preserveBoundary: true,
        );

        expect(config.identifier, 'item.0');
        expect(config.label, 'Built-in');
        expect(config.hint, 'Extra hint');
        expect(config.tooltip, 'Tip');
        expect(config.liveRegion, isTrue);
        expect(config.headingLevel, 2);
        expect(config.validationResult, SemanticsValidationResult.valid);
        expect(
          config.customSemanticsActions.keys,
          containsAll([existingAction, addedAction]),
        );
        expect(config.isSemanticBoundary, isTrue);
        expect(config.explicitChildNodes, isTrue);
      },
    );

    test('equality, hashCode, and debugFillProperties', () {
      const a = MzSliverSemanticsResolver(_sampleFullResolver);
      const b = MzSliverSemanticsResolver(_sampleFullResolver);
      const c = MzSliverSemanticsResolver.identifiers(_sampleIdResolver);
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
      expect(
        MzSliverSemanticsResolver.merge(a, c),
        equals(MzSliverSemanticsResolver.merge(b, c)),
      );

      final builder = DiagnosticPropertiesBuilder();
      MzSliverSemanticsResolver.disabled.debugFillProperties(builder);
      expect(
        builder.properties.any((p) => p.name == 'disabled' && p.value == true),
        isTrue,
      );
    });
  });

  group('Widget integration', () {
    testWidgets(
      '0 resolver calls when semantics is OFF',
      semanticsEnabled: false,
      (tester) async {
        var calls = 0;
        await tester.pumpWidget(
          MzSliverSemantics(
            scopeId: 'orders',
            resolver: MzSliverSemanticsResolver((target) {
              calls++;
              return SemanticsProperties(identifier: 'target.$target');
            }),
            child: _scrollView(
              MzSliver.builder(
                itemCount: 5,
                itemExtent: 48,
                reorder: MzReorderConfig(onReorder: (_) {}),
                itemBuilder: (context, i) => Row(
                  key: ValueKey('row-$i'),
                  children: [
                    const MzDragHandle(child: SizedBox(width: 24, height: 24)),
                    Text('Item $i'),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(calls, 0);

        // Enabling semantics later immediately populates identifiers without
        // requiring any widget rebuild.
        final handle = tester.ensureSemantics();
        try {
          await tester.pump();
          expect(calls, greaterThan(0));
          expect(
            find.bySemanticsIdentifier(
              'target.${const MzSliverViewTarget(scopeId: 'orders')}',
            ),
            findsOneWidget,
          );
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets('injects view and drag handle identifiers with itemKey when '
        'semantics is ON', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MzSliverSemantics(
            resolver: MzSliverSemanticsResolver.identifiers(
              (target) => switch (target) {
                MzSliverViewTarget(:final scopeId) => 'sliver.$scopeId',
                MzSliverDragHandleTarget(
                  :final scopeId,
                  :final index,
                  :final itemKey,
                ) =>
                  '$scopeId.handle.$index.'
                      '${(itemKey as ValueKey<String>?)?.value}',
              },
            ),
            child: _scrollView(
              MzSliver.builder(
                semanticsId: 'tasks',
                itemCount: 3,
                itemExtent: 48,
                reorder: MzReorderConfig(onReorder: (_) {}),
                itemBuilder: (context, i) => Row(
                  key: ValueKey<String>('k$i'),
                  children: [
                    const MzDragHandle(child: SizedBox(width: 24, height: 24)),
                    Text('Task $i'),
                  ],
                ),
              ),
            ),
          ),
        );

        expect(find.bySemanticsIdentifier('sliver.tasks'), findsOneWidget);
        expect(find.bySemanticsIdentifier('tasks.handle.0.k0'), findsOneWidget);
        expect(find.bySemanticsIdentifier('tasks.handle.1.k1'), findsOneWidget);
        expect(find.bySemanticsIdentifier('tasks.handle.2.k2'), findsOneWidget);
      } finally {
        handle.dispose();
      }
    });

    testWidgets(
      'precedence: Widget > Subtree .merge > Root with field merge and '
      '.disabled opt-out',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          var rootCalls = 0;
          await tester.pumpWidget(
            MzSliverSemantics(
              scopeId: 'root-scope',
              resolver: MzSliverSemanticsResolver((target) {
                rootCalls++;
                return switch (target) {
                  MzSliverViewTarget(:final scopeId) => SemanticsProperties(
                    identifier: 'root.$scopeId',
                    hint: 'root-hint',
                    tooltip: 'root-tip',
                  ),
                  MzSliverDragHandleTarget(:final index) => SemanticsProperties(
                    identifier: 'root.drag.$index',
                    hint: 'root-drag-hint',
                  ),
                };
              }),
              child: _host(
                Column(
                  children: [
                    Expanded(
                      child: MzSliverSemantics.merge(
                        scopeId: 'sub-scope',
                        resolver: MzSliverSemanticsResolver(
                          (target) => switch (target) {
                            MzSliverViewTarget() => const SemanticsProperties(
                              hint: 'sub-hint',
                            ),
                            MzSliverDragHandleTarget() => null,
                          },
                        ),
                        child: CustomScrollView(
                          slivers: [
                            MzSliver.builder(
                              semantics: MzSliverSemanticsResolver(
                                (target) => switch (target) {
                                  MzSliverViewTarget() =>
                                    const SemanticsProperties(
                                      identifier: 'widget.view',
                                    ),
                                  MzSliverDragHandleTarget() => null,
                                },
                              ),
                              itemCount: 1,
                              itemExtent: 48,
                              reorder: MzReorderConfig(onReorder: (_) {}),
                              itemBuilder: (_, i) => Row(
                                key: ValueKey(i),
                                children: const [
                                  MzDragHandle(
                                    semanticsIdentifier: 'explicit.handle',
                                    child: SizedBox(width: 24, height: 24),
                                  ),
                                  Text('Row 0'),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: CustomScrollView(
                        slivers: [
                          MzSliver.builder(
                            semantics: MzSliverSemanticsResolver.disabled,
                            itemCount: 1,
                            itemExtent: 48,
                            reorder: MzReorderConfig(onReorder: (_) {}),
                            itemBuilder: (_, i) => Row(
                              key: ValueKey('off-$i'),
                              children: const [
                                MzDragHandle(
                                  child: SizedBox(width: 24, height: 24),
                                ),
                                Text('Opted Out'),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );

          final viewFinder = find.bySemanticsIdentifier('widget.view');
          expect(viewFinder, findsOneWidget);
          final viewData = tester.getSemantics(viewFinder).getSemanticsData();
          expect(viewData.identifier, 'widget.view');
          expect(viewData.hint, 'sub-hint');
          expect(viewData.tooltip, 'root-tip');

          final handleFinder = find.bySemanticsIdentifier('explicit.handle');
          expect(handleFinder, findsOneWidget);
          final handleData = tester
              .getSemantics(handleFinder)
              .getSemanticsData();
          expect(handleData.identifier, 'explicit.handle');
          expect(handleData.hint, 'root-drag-hint');

          // Opted-out sliver never produced root.root-scope or root.drag.0.
          expect(find.bySemanticsIdentifier('root.root-scope'), findsNothing);
          expect(find.bySemanticsIdentifier('root.drag.0'), findsNothing);
          expect(rootCalls, greaterThan(0));
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'MzDragHandle.semantics disabled stops inheritance on handle only',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          var handleCalls = 0;
          await tester.pumpWidget(
            MzSliverSemantics(
              resolver: MzSliverSemanticsResolver.identifiers((target) {
                if (target is MzSliverDragHandleTarget) {
                  handleCalls++;
                  return 'drag.${target.index}';
                }
                return 'view';
              }),
              child: _scrollView(
                MzSliver.builder(
                  itemCount: 1,
                  itemExtent: 48,
                  reorder: MzReorderConfig(onReorder: (_) {}),
                  itemBuilder: (_, i) => const Row(
                    children: [
                      MzDragHandle(
                        semantics: MzSliverSemanticsResolver.disabled,
                        child: SizedBox(width: 24, height: 24),
                      ),
                      Text('Item'),
                    ],
                  ),
                ),
              ),
            ),
          );

          expect(find.bySemanticsIdentifier('view'), findsOneWidget);
          expect(find.bySemanticsIdentifier('drag.0'), findsNothing);
          expect(handleCalls, 0);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets('preserves child Semantics identifiers in RenderMzSliver and '
        'reorderable items', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MzSliverSemantics(
            resolver: MzSliverSemanticsResolver.identifiers(
              (target) => switch (target) {
                MzSliverViewTarget() => 'list.root',
                MzSliverDragHandleTarget(:final index) => 'list.drag.$index',
              },
            ),
            child: _scrollView(
              MzSliver.builder(
                itemCount: 2,
                itemExtent: 48,
                reorder: MzReorderConfig(onReorder: (_) {}),
                itemBuilder: (_, i) => Row(
                  key: ValueKey('item-$i'),
                  children: [
                    const MzDragHandle(child: SizedBox(width: 24, height: 24)),
                    Semantics(
                      identifier: 'child.label.$i',
                      child: Text('Row $i'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        expect(find.bySemanticsIdentifier('list.root'), findsOneWidget);
        expect(find.bySemanticsIdentifier('list.drag.0'), findsOneWidget);
        expect(find.bySemanticsIdentifier('list.drag.1'), findsOneWidget);
        expect(find.bySemanticsIdentifier('child.label.0'), findsOneWidget);
        expect(find.bySemanticsIdentifier('child.label.1'), findsOneWidget);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('respects ExcludeSemantics without forcing nodes into the '
        'semantics tree', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MzSliverSemantics(
            resolver: MzSliverSemanticsResolver.identifiers(
              (target) => switch (target) {
                MzSliverViewTarget() => 'excluded.view',
                MzSliverDragHandleTarget(:final index) =>
                  'excluded.drag.$index',
              },
            ),
            child: _host(
              ExcludeSemantics(
                child: CustomScrollView(
                  slivers: [
                    MzSliver.builder(
                      itemCount: 2,
                      itemExtent: 48,
                      reorder: MzReorderConfig(onReorder: (_) {}),
                      itemBuilder: (_, i) => const Row(
                        children: [
                          MzDragHandle(child: SizedBox(width: 24, height: 24)),
                          Text('Hidden'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        expect(find.bySemanticsIdentifier('excluded.view'), findsNothing);
        expect(find.bySemanticsIdentifier('excluded.drag.0'), findsNothing);
        expect(find.bySemanticsIdentifier('excluded.drag.1'), findsNothing);
      } finally {
        handle.dispose();
      }
    });

    testWidgets(
      'toggling MzSliver.semantics dynamically updates semantics without '
      'remounting stateful items',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          var mounts = 0;
          Widget buildTree(MzSliverSemanticsResolver? resolver) => _scrollView(
            MzSliver.builder(
              semantics: resolver,
              semanticsId: resolver == null ? null : 'dyn',
              itemCount: 1,
              itemExtent: 48,
              itemBuilder: (_, i) => _MountCounter(
                key: const ValueKey('s0'),
                onInit: () => mounts++,
              ),
            ),
          );

          await tester.pumpWidget(buildTree(null));
          expect(mounts, 1);
          expect(find.bySemanticsIdentifier('sliver.dyn'), findsNothing);

          await tester.pumpWidget(
            buildTree(
              MzSliverSemanticsResolver.identifiers(
                (t) => t is MzSliverViewTarget ? 'sliver.${t.scopeId}' : null,
              ),
            ),
          );
          expect(mounts, 1);
          expect(find.bySemanticsIdentifier('sliver.dyn'), findsOneWidget);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'live drag handle index updates without rebuilding const MzDragHandle',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          var keys = ['a', 'b'];
          Widget buildTree() => MzSliverSemantics(
            resolver: MzSliverSemanticsResolver.identifiers(
              (t) => switch (t) {
                MzSliverDragHandleTarget(:final index, :final itemKey) =>
                  'drag.$index.${(itemKey as ValueKey<String>?)?.value}',
                _ => null,
              },
            ),
            child: _scrollView(
              MzSliver.builder(
                itemCount: keys.length,
                itemExtent: 48,
                findChildIndexCallback: (k) =>
                    k is ValueKey<String> ? keys.indexOf(k.value) : null,
                reorder: MzReorderConfig(onReorder: (_) {}),
                itemBuilder: (_, i) => _ConstHandleRow(key: ValueKey(keys[i])),
              ),
            ),
          );

          await tester.pumpWidget(buildTree());
          expect(find.bySemanticsIdentifier('drag.0.a'), findsOneWidget);
          expect(find.bySemanticsIdentifier('drag.1.b'), findsOneWidget);

          keys = ['b', 'a'];
          await tester.pumpWidget(buildTree());
          expect(find.bySemanticsIdentifier('drag.0.b'), findsOneWidget);
          expect(find.bySemanticsIdentifier('drag.1.a'), findsOneWidget);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'MzSliverSemantics.of, maybeOf, wrap, and MzSliverSemanticsSlot',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          MzSliverSemanticsResolver? outsideMaybe;
          late MzSliverSemanticsResolver outsideOf;
          await tester.pumpWidget(
            _host(
              Builder(
                builder: (context) {
                  outsideMaybe = MzSliverSemantics.maybeOf(context);
                  outsideOf = MzSliverSemantics.of(context);
                  return MzSliverSemanticsSlot(
                    resolver: MzSliverSemanticsResolver.identifiers(
                      (_) => 'slot.id',
                    ),
                    target: const MzSliverViewTarget(),
                    child: const Text('Slot'),
                  );
                },
              ),
            ),
          );
          expect(outsideMaybe, isNull);
          expect(outsideOf.isDisabled, isTrue);
          expect(find.bySemanticsIdentifier('slot.id'), findsOneWidget);

          const theme = MzSliverSemantics(
            scopeId: 'wrapped',
            resolver: MzSliverSemanticsResolver(_sampleFullResolver),
            child: SizedBox.shrink(),
          );
          late BuildContext ctx;
          await tester.pumpWidget(
            _host(
              Builder(
                builder: (context) {
                  ctx = context;
                  return theme.wrap(
                    context,
                    Builder(
                      builder: (inner) =>
                          Text(MzSliverSemantics.scopeIdOf(inner) ?? 'none'),
                    ),
                  );
                },
              ),
            ),
          );
          expect(find.text('wrapped'), findsOneWidget);
          expect(ctx.mounted, isTrue);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets('identifier-only updates on MzSliver, MzDragHandle, and '
        'MzSliverSemanticsSlot flush SemanticsOwner updates without remounting '
        'child state', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        var sliverId = 'view.v1';
        var handleId = 'drag.v1';
        var slotId = 'slot.v1';
        var sliverChildMounts = 0;
        var slotChildMounts = 0;

        Widget buildTree() => _host(
          Column(
            children: [
              MzSliverSemanticsSlot(
                resolver: MzSliverSemanticsResolver.identifiers((_) => slotId),
                target: const MzSliverViewTarget(),
                child: _MountCounter(
                  key: const ValueKey('slot-child'),
                  onInit: () => slotChildMounts++,
                ),
              ),
              Expanded(
                child: MzSliverSemantics(
                  resolver: MzSliverSemanticsResolver.identifiers(
                    (t) => switch (t) {
                      MzSliverViewTarget() => sliverId,
                      MzSliverDragHandleTarget() => handleId,
                    },
                  ),
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: 1,
                        itemExtent: 48,
                        reorder: MzReorderConfig(onReorder: (_) {}),
                        itemBuilder: (_, _) => Row(
                          children: [
                            const MzDragHandle(
                              child: SizedBox(width: 24, height: 24),
                            ),
                            _MountCounter(
                              key: const ValueKey('sliver-child'),
                              onInit: () => sliverChildMounts++,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );

        await tester.pumpWidget(buildTree());
        expect(find.bySemanticsIdentifier('view.v1'), findsOneWidget);
        expect(find.bySemanticsIdentifier('drag.v1'), findsOneWidget);
        expect(find.bySemanticsIdentifier('slot.v1'), findsOneWidget);
        expect(sliverChildMounts, 1);
        expect(slotChildMounts, 1);

        var semanticsUpdates = 0;
        final owner = tester
            .renderObject(find.byType(MzSliver))
            .owner!
            .semanticsOwner!;
        void onUpdate() => semanticsUpdates++;
        owner.addListener(onUpdate);
        addTearDown(() => owner.removeListener(onUpdate));

        // 1. Identifier-only update on RenderMzSliver.
        sliverId = 'view.v2';
        await tester.pumpWidget(buildTree());
        expect(semanticsUpdates, greaterThan(0));
        expect(find.bySemanticsIdentifier('view.v2'), findsOneWidget);
        expect(sliverChildMounts, 1);

        // 2. Identifier-only update on MzDragHandle.
        semanticsUpdates = 0;
        handleId = 'drag.v2';
        await tester.pumpWidget(buildTree());
        expect(semanticsUpdates, greaterThan(0));
        expect(find.bySemanticsIdentifier('drag.v2'), findsOneWidget);
        expect(sliverChildMounts, 1);

        // 3. Identifier-only update on MzSliverSemanticsSlot.
        semanticsUpdates = 0;
        slotId = 'slot.v2';
        await tester.pumpWidget(buildTree());
        expect(semanticsUpdates, greaterThan(0));
        expect(find.bySemanticsIdentifier('slot.v2'), findsOneWidget);
        expect(slotChildMounts, 1);
      } finally {
        handle.dispose();
      }
    });
  });
}

SemanticsProperties? _sampleFullResolver(MzSliverSemanticTarget target) =>
    switch (target) {
      MzSliverViewTarget(:final scopeId) => SemanticsProperties(
        identifier: 'sliver.$scopeId',
        label: 'Inbox list',
      ),
      MzSliverDragHandleTarget() => null,
    };

String? _sampleIdResolver(MzSliverSemanticTarget target) => switch (target) {
  MzSliverViewTarget() => null,
  MzSliverDragHandleTarget(:final scopeId, :final index) =>
    '$scopeId.drag.$index',
};

class _MountCounter extends StatefulWidget {
  const _MountCounter({super.key, required this.onInit});
  final VoidCallback onInit;

  @override
  State<_MountCounter> createState() => _MountCounterState();
}

class _MountCounterState extends State<_MountCounter> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => const Text('Stateful');
}

class _ConstHandleRow extends StatelessWidget {
  const _ConstHandleRow({super.key});

  @override
  Widget build(BuildContext context) => const Row(
    children: [
      MzDragHandle(child: SizedBox(width: 24, height: 24)),
      Text('Const Row'),
    ],
  );
}
