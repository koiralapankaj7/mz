import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_sliver_example/shell/gallery_theme.dart';

import 'support/gallery_harness.dart';

Finder get _panel => find.byKey(const ValueKey('control-panel'));

bool _inPanel(FocusNode node) {
  final context = node.context;
  if (context == null) return false;
  final panel = _panel.evaluate().single;
  var found = false;
  context.visitAncestorElements((element) {
    found = identical(element, panel);
    return !found;
  });
  return found;
}

ScrollPosition _panelPosition(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(of: _panel, matching: find.byType(Scrollable)).first,
    )
    .position;

double _contentTop(WidgetTester tester) =>
    FocusManager.instance.primaryFocus!.rect.top +
    _panelPosition(tester).pixels;

Future<List<double>> _tabThroughPanel(WidgetTester tester) async {
  final visited = <FocusNode>[FocusManager.instance.primaryFocus!];
  final tops = <double>[_contentTop(tester)];
  for (var i = 0; i < 200; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final node = FocusManager.instance.primaryFocus!;
    if (!_inPanel(node) || visited.contains(node)) break;
    visited.add(node);
    tops.add(_contentTop(tester));
  }
  return tops;
}

void main() {
  for (final brightness in Brightness.values) {
    group('$brightness theme', () {
      final theme = buildGalleryTheme(brightness, Colors.indigo);
      final primary = theme.colorScheme.primary;
      const focused = {WidgetState.focused};
      const idle = <WidgetState>{};

      BorderSide? side(
        WidgetStateProperty<BorderSide?>? property,
        Set<WidgetState> states,
      ) => property?.resolve(states);

      test('focused chips get a primary outline', () {
        final chipSide = theme.chipTheme.side;
        expect(chipSide, isA<WidgetStateBorderSide>());
        final resolved = WidgetStateProperty.resolveAs<BorderSide?>(
          chipSide,
          focused,
        );
        expect(resolved?.color, primary);
        expect(resolved?.width, 2);
        // Idle chips keep Material 3's default outline, spelled out so
        // the side never resolves to null (ChipThemeData.lerp throws).
        expect(
          WidgetStateProperty.resolveAs<BorderSide?>(chipSide, idle)?.color,
          theme.colorScheme.outlineVariant,
        );
        expect(
          WidgetStateProperty.resolveAs<BorderSide?>(chipSide, {
            WidgetState.selected,
          })?.color,
          Colors.transparent,
        );
      });

      test('focused buttons get a primary outline', () {
        for (final style in [
          theme.textButtonTheme.style,
          theme.outlinedButtonTheme.style,
          theme.filledButtonTheme.style,
          theme.iconButtonTheme.style,
        ]) {
          expect(side(style?.side, focused)?.color, primary);
          expect(side(style?.side, idle), isNull);
        }
      });
    });
  }

  testWidgets('a focused chip paints the outline in the dark theme', (
    tester,
  ) async {
    final theme = buildGalleryTheme(Brightness.dark, Colors.indigo);
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Center(
            child: ChoiceChip(
              label: const Text('Chip'),
              selected: false,
              focusNode: node,
              onSelected: (_) {},
            ),
          ),
        ),
      ),
    );
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    node.requestFocus();
    await tester.pumpAndSettle();
    final shape = tester
        .widget<Material>(
          find
              .descendant(
                of: find.byType(ChoiceChip),
                matching: find.byType(Material),
              )
              .first,
        )
        .shape;
    expect(shape, isA<OutlinedBorder>());
    expect((shape! as OutlinedBorder).side.color, theme.colorScheme.primary);
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
  });

  testWidgets('a theme change keeps the control panel scroll position, so '
      'the web engine keeps the focused control in the DOM', (tester) async {
    await pumpPage(tester, 'theming', size: const Size(1400, 900));
    await tester.pumpAndSettle();
    ScrollableState state() => tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(const ValueKey('control-panel')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    ScrollPosition position() => state().position;
    final before = position();
    final stateBefore = state();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Teal'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'dark'));
    await tester.pumpAndSettle();
    expect(identical(state(), stateBefore), isTrue, reason: 'state');
    expect(identical(position(), before), isTrue);
  }, variant: TargetPlatformVariant.all());

  group('control panel tab order', () {
    for (final id in ['reorder-list', 'heavy-rows', 'pinned-headers']) {
      testWidgets('Tab walks the $id control panel in order, then leaves it', (
        tester,
      ) async {
        await pumpPage(tester, id, size: const Size(1400, 900));
        await tester.pumpAndSettle();
        final tile = find
            .descendant(of: _panel, matching: find.byType(SwitchListTile))
            .first;
        final focus = tester.element(
          find.descendant(of: tile, matching: find.byType(Focus)).first,
        );
        Element? inside;
        focus.visitChildren((child) => inside ??= child);
        Focus.of(inside!, createDependency: false).requestFocus();
        await tester.pumpAndSettle();
        final start = FocusManager.instance.primaryFocus!;
        expect(_inPanel(start), isTrue, reason: '$start');

        final tops = await _tabThroughPanel(tester);
        for (var i = 1; i < tops.length; i++) {
          expect(
            tops[i],
            greaterThanOrEqualTo(tops[i - 1] - 1),
            reason: 'step $i went up: $tops',
          );
        }
        expect(_inPanel(FocusManager.instance.primaryFocus!), isFalse);
        final position = _panelPosition(tester);
        expect(
          tops.last,
          greaterThan(position.maxScrollExtent),
          reason: 'the last screenful of controls was reached: $tops',
        );
      });
    }
  });
}
