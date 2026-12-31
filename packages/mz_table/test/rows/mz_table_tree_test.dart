import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/edit_harness.dart' show editorField, textEditor;
import '../support/grouped_rows.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart' show dataRow, renderRow;

void main() {
  group('mz table tree', () {
    late List<(String, MzTreeNode)> shown;
    final toggled = <Object>[];
    setUp(() {
      shown = _collapsed;
      toggled.clear();
    });

    List<MzColumnNode> nameColumn() => [
      MzColumn(
        id: 'name',
        width: const MzColumnWidth.fixed(200),
        text: (i) => shown[i].$1,
      ),
    ];

    Widget table({
      List<MzColumnNode>? columns,
      MzTableTree? tree,
      bool toggles = true,
      MzTableGestures? gestures,
      MzTableNavigation? navigation,
    }) => StatefulBuilder(
      builder: (context, setState) => MzTable.builder(
        rowCount: shown.length,
        rowKey: (i) => shown[i].$1,
        treeAt: (i) => shown[i].$2,
        columns: columns ?? nameColumn(),
        gestures: gestures,
        navigation: navigation,
        tree:
            tree ??
            MzTableTree(
              onExpansionChanged: !toggles
                  ? null
                  : (change) => setState(() {
                      toggled.add(change.key);
                      shown = identical(shown, _collapsed)
                          ? _expanded
                          : _collapsed;
                    }),
            ),
      ),
    );

    /// The start of the painted name text of row [index].
    double textStart(WidgetTester tester, int index, {Object id = 'name'}) =>
        renderRow(tester, dataRow(index)).debugTextRects[id]!.left;

    testWidgets('the tree column indents, marks and asks to toggle', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        await pumpGrouped(tester, table(), width: 300, height: 300);
        expect(findToggleLabel('src', expanded: false), findsOneWidget);
        // A leaf has no marker.
        expect(findToggleLabel('README', expanded: false), findsNothing);
        await tester.tapAt(const Offset(30, 40 + 20));
        await tester.pump();
        expect(toggled, ['src']);
        expect(findToggleLabel('src', expanded: true), findsOneWidget);
        expect(dataRow(1), findsOneWidget);
        expect(renderRow(tester, dataRow(1)).debugCellTexts['name'], 'b.dart');
      });
    });

    testWidgets('without a column the marker skips the row number column', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        await pumpGrouped(
          tester,
          table(columns: [MzColumn.rowNumber(), ...nameColumn()]),
        );
        expect(findToggleLabel('src', expanded: false), findsOneWidget);
        final number = renderRow(
          tester,
          dataRow(0),
        ).debugCellRects.values.first;
        // A tap on the name cell's disclosure (past the row number column)
        // toggles.
        await tester.tapAt(Offset(number.right + 20, 40 + 20));
        await tester.pump();
        expect(toggled, ['src']);
      });
    });

    testWidgets('column: puts the tree in another column', (tester) async {
      await withSemantics(tester, () async {
        await pumpGrouped(
          tester,
          table(
            columns: [
              MzColumn(
                id: 'size',
                width: const MzColumnWidth.fixed(100),
                text: (i) => '${shown[i].$1.length} B',
              ),
              ...nameColumn(),
            ],
            tree: MzTableTree(
              column: 'name',
              onExpansionChanged: (change) => toggled.add(change.key),
            ),
          ),
        );
        expect(findToggleLabel('src', expanded: false), findsOneWidget);
        // The first column has no marker: a tap there toggles nothing.
        await tester.tapAt(const Offset(10, 40 + 20));
        await tester.pump(kDoubleTapTimeout);
        expect(toggled, isEmpty);
        await tester.tapAt(const Offset(100 + 20, 40 + 20));
        await tester.pump(kDoubleTapTimeout);
        expect(toggled, ['src']);
      });
    });

    testWidgets('a screen reader expands and collapses a tree row', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpGrouped(tester, table());
      final expand = find.semantics.byAction(SemanticsAction.expand);
      expect(expand, findsOneWidget);
      tester.semantics.performAction(expand, SemanticsAction.expand);
      await tester.pump();
      expect(toggled, ['src']);
      expect(findToggleLabel('src', expanded: true), findsOneWidget);
      expect(find.semantics.byAction(SemanticsAction.collapse), findsOneWidget);
      // A leaf says nothing of expanding.
      final leaf = find.semantics.byLabel('README').evaluate().single;
      expect(expandedOf(leaf), isNull);
      semantics.dispose();
    });

    testWidgets(
      'without onExpansionChanged the markers show and taps do nothing',
      (tester) async {
        await withSemantics(tester, () async {
          await pumpGrouped(tester, table(toggles: false));
          expect(findToggleLabel('src', expanded: false), findsOneWidget);
          expect(find.semantics.byAction(SemanticsAction.expand), findsNothing);
          await tester.tapAt(const Offset(30, 40 + 20));
          await tester.pump();
          expect(toggled, isEmpty);
        });
      },
    );

    // A tap toggles a branch on its disclosure (the indent and the marker
    // before the text), as a tree view's expander does: a click on the
    // name leaves the branch. A touch's disclosure is at least 48 wide.
    for (final direction in TextDirection.values) {
      testWidgets('${direction.name}: a mouse click toggles a branch on its '
          'disclosure only', (tester) async {
        shown = _expanded;
        await pumpGrouped(tester, table(), width: 300, direction: direction);
        final rtl = direction == TextDirection.rtl;
        double x(double fromStart) => rtl ? 300 - fromStart : fromStart;
        // The marker is 8 in and 16 wide, the text starts at 28.
        await tester.tapAt(
          Offset(x(60), 40 + 20),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(kDoubleTapTimeout);
        expect(toggled, isEmpty);
        // A touch there is on its 48 wide disclosure.
        await tester.tapAt(Offset(x(40), 40 + 20));
        await tester.pump(kDoubleTapTimeout);
        expect(toggled, ['src']);
        // A leaf's row has no disclosure.
        shown = _expanded;
        await tester.pumpWidget(Container());
        await pumpGrouped(tester, table(), width: 300, direction: direction);
        await tester.tapAt(
          Offset(x(16 + 15), 40 + 40 + 20),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(kDoubleTapTimeout);
        expect(toggled, ['src']);
        await tester.tapAt(
          Offset(x(15), 40 + 20),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(toggled, ['src', 'src']);
      });
    }

    testWidgets('a tap on the disclosure does not reach the row taps', (
      tester,
    ) async {
      final taps = <int>[];
      await pumpGrouped(
        tester,
        table(
          gestures: MzTableGestures(
            onRowTap: (tap) {
              taps.add(tap.index);
              return .forwarded;
            },
          ),
        ),
      );
      // On the marker: the branch toggles, the row's tap loses the arena.
      await tester.tapAt(const Offset(20, 40 + 20));
      await tester.pump(kDoubleTapTimeout);
      expect(toggled, ['src']);
      expect(taps, isEmpty);
      // On the text: the row's tap, no toggle.
      await tester.tapAt(const Offset(150, 40 + 20));
      await tester.pump(kDoubleTapTimeout);
      expect(toggled, ['src']);
      expect(taps, [0]);
    });

    testWidgets('a drag across the disclosure does not toggle', (tester) async {
      await pumpGrouped(tester, table());
      await tester.dragFrom(const Offset(20, 40 + 20), const Offset(0, 30));
      await tester.pumpAndSettle();
      expect(toggled, isEmpty);
    });

    testWidgets('rows indent 16 per level by default', (tester) async {
      shown = _expanded;
      await pumpGrouped(tester, table());
      // 8 text padding; a branch adds its 16 marker and 4 gap.
      expect(textStart(tester, 2), 8);
      expect(textStart(tester, 1), 8 + 16);
      expect(textStart(tester, 0), 8 + 16 + 4);
    });

    testWidgets('MzTableTree.indent sets the indent per tree level', (
      tester,
    ) async {
      shown = _expanded;
      await pumpGrouped(tester, table(tree: const MzTableTree(indent: 64)));
      expect(textStart(tester, 1), 8 + 64);
    });

    testWidgets('a widget cell gets the indent and the marker too', (
      tester,
    ) async {
      shown = _expanded;
      await withSemantics(tester, () async {
        await pumpGrouped(
          tester,
          table(
            columns: [
              MzColumn(
                id: 'name',
                width: const MzColumnWidth.fixed(200),
                cellBuilder: (context, cell) => Text('w ${shown[cell.row].$1}'),
              ),
            ],
          ),
        );
        // 8 text padding, then the 16 marker and its 4 gap on a branch.
        expect(tester.getTopLeft(find.text('w src')).dx, 8 + 16 + 4);
        // A leaf one level down: 8 and 16 of indent.
        expect(tester.getTopLeft(find.text('w b.dart')).dx, 8 + 16);
        expect(tester.getTopLeft(find.text('w README')).dx, 8);
        // The disclosure is where the marker shows.
        await tester.tapAt(const Offset(14, 40 + 20));
        await tester.pump(kDoubleTapTimeout);
        expect(toggled, ['src']);
      });
    });

    testWidgets('a branch whose row has its own revision shows itself '
        'expanded', (tester) async {
      await pumpGrouped(
        tester,
        StatefulBuilder(
          builder: (context, setState) => MzTable(
            delegate: MzTableBuilderDelegate(
              rowCount: shown.length,
              rowKey: (i) => shown[i].$1,
              treeAt: (i) => shown[i].$2,
            ),
            columns: nameColumn(),
            tree: MzTableTree(
              onExpansionChanged: (change) => setState(() => shown = _expanded),
            ),
          ),
        ),
      );
      final semantics = tester.ensureSemantics();
      await tester.tapAt(const Offset(20, 40 + 20));
      await tester.pump();
      expect(findToggleLabel('src', expanded: true), findsOneWidget);
      semantics.dispose();
    });

    for (final direction in TextDirection.values) {
      testWidgets('${direction.name}: the arrows open and close the focused '
          'branch, row and cell focus', (tester) async {
        final rtl = direction == TextDirection.rtl;
        final open = rtl
            ? LogicalKeyboardKey.arrowLeft
            : LogicalKeyboardKey.arrowRight;
        final close = rtl
            ? LogicalKeyboardKey.arrowRight
            : LogicalKeyboardKey.arrowLeft;
        for (final navigation in const [
          MzTableNavigation.rows(),
          MzTableNavigation.cells(),
        ]) {
          shown = _collapsed;
          toggled.clear();
          await pumpGrouped(
            tester,
            table(navigation: navigation),
            width: 300,
            direction: direction,
          );
          // Focus the branch's cell, off its marker.
          await tester.tapAt(Offset(rtl ? 300 - 150 : 150, 40 + 20));
          await tester.pump(kDoubleTapTimeout);
          await tester.sendKeyEvent(open);
          await tester.pump();
          expect(toggled, ['src']);
          expect(shown, same(_expanded));
          // The other arrow closes it.
          await tester.sendKeyEvent(close);
          await tester.pump();
          expect(toggled, ['src', 'src']);
          expect(shown, same(_collapsed));
          await tester.pumpWidget(Container());
        }
      });
    }

    for (final direction in TextDirection.values) {
      testWidgets('${direction.name}: in row focus the arrows go to an open '
          "branch's first child and to a child's parent", (tester) async {
        final rtl = direction == TextDirection.rtl;
        final open = rtl
            ? LogicalKeyboardKey.arrowLeft
            : LogicalKeyboardKey.arrowRight;
        final close = rtl
            ? LogicalKeyboardKey.arrowRight
            : LogicalKeyboardKey.arrowLeft;
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await pumpGrouped(
          tester,
          StatefulBuilder(
            builder: (context, setState) => MzTable.builder(
              rowCount: shown.length,
              rowKey: (i) => shown[i].$1,
              treeAt: (i) => shown[i].$2,
              columns: nameColumn(),
              controller: controller,
              navigation: const MzTableNavigation.rows(),
              tree: MzTableTree(
                onExpansionChanged: (change) => setState(() {
                  toggled.add(change.key);
                  shown = identical(shown, _collapsed) ? _expanded : _collapsed;
                }),
              ),
            ),
          ),
          width: 300,
          direction: direction,
        );
        await tester.tapAt(Offset(rtl ? 300 - 150 : 150, 40 + 20));
        await tester.pump(kDoubleTapTimeout);
        Future<void> key(LogicalKeyboardKey key) async {
          await tester.sendKeyEvent(key);
          await tester.pump();
        }

        await key(open);
        expect(toggled, ['src']);
        await key(open);
        expect(controller.cursor.value?.rowKey, 'b.dart');
        await key(close);
        expect(controller.cursor.value?.rowKey, 'src');
        // A root leaf has no parent: the focus stays.
        await key(LogicalKeyboardKey.end);
        expect(controller.cursor.value?.rowKey, 'README');
        await key(close);
        expect(controller.cursor.value?.rowKey, 'README');
        expect(toggled, ['src']);
      });
    }

    test('MzTreeNode compares by value', () {
      const a = MzTreeNode(depth: 1, hasChildren: true, expanded: false);
      expect(a, const MzTreeNode(depth: 1, hasChildren: true, expanded: false));
      expect(
        a == const MzTreeNode(depth: 1, hasChildren: true, expanded: true),
        isFalse,
      );
      expect(
        a.hashCode,
        const MzTreeNode(depth: 1, hasChildren: true, expanded: false).hashCode,
      );
    });
  });

  group('indents', () {
    final names = [for (final (n, _) in _tree) n];

    testWidgets('MzTableTree.indent sets the indent per tree level', (
      tester,
    ) async {
      await tester.pumpWidget(_app(names));
      // Default: 8 padding + 16 per level.
      expect(_start(tester, 2), 8 + 2 * 16);

      await tester.pumpWidget(_app(names, tree: const MzTableTree(indent: 30)));
      expect(_start(tester, 2), 8 + 2 * 30);
      // A row with children adds its expand marker (16) and gap (4).
      expect(_start(tester, 0), 8 + 20);
    });

    testWidgets('the toggle indent and label padding place group labels', (
      tester,
    ) async {
      await tester.pumpWidget(_app([_group, 'a']));
      // Padding, one level of indent, then the marker (16) and gap (4).
      expect(_groupStart(tester), 8 + 16 + 20);

      await tester.pumpWidget(
        _app(
          [_group, 'a'],
          theme: const MzTableThemeData(
            toggleTheme: MzTableToggleThemeData(
              indent: 24,
              labelPadding: EdgeInsetsDirectional.only(start: 2),
            ),
          ),
        ),
      );
      expect(_groupStart(tester), 2 + 24 + 20);
    });

    testWidgets('row themes give each row kind its cell style', (tester) async {
      final body = MzCellStyle.from(padding: const EdgeInsets.only(left: 20));
      final group = MzCellStyle.from(background: const Color(0xff00ff00));
      final header = MzCellStyle.from(background: const Color(0xffff0000));
      await tester.pumpWidget(_app([_group, 'a']));
      expect(_start(tester, 1), 8);

      await tester.pumpWidget(
        _app(
          [_group, 'a'],
          theme: MzTableThemeData(
            cellStyle: body,
            groupTheme: MzTableRowThemeData(cellStyle: group),
            headerTheme: MzTableRowThemeData(cellStyle: header),
          ),
        ),
      );
      // Data rows: their padding reaches the painted text.
      expect(_start(tester, 1), 20);
      // The group and header rows paint their own cell backgrounds.
      RenderMzTableRow row(MzTableRowRole role) => tester
          .renderObjectList<RenderMzTableRow>(
            find.byWidgetPredicate((w) => w is RawMzTableRow && w.role == role),
          )
          .first;
      expect(
        row(MzTableRowRole.group),
        paints..rect(color: const Color(0xff00ff00)),
      );
      expect(
        row(MzTableRowRole.header),
        paints..rect(color: const Color(0xffff0000)),
      );
    });

    test('MzTableRowThemeData.cellStyle merges and compares', () {
      final a = MzTableRowThemeData(cellStyle: MzCellStyle.from());
      expect(a, MzTableRowThemeData(cellStyle: MzCellStyle.from()));
      expect(a == const MzTableRowThemeData(), isFalse);
      expect(const MzTableRowThemeData().merge(a).cellStyle, isNotNull);
      expect(
        const MzTableRowThemeData().copyWith(cellStyle: MzCellStyle.from()),
        a,
      );
    });
  });

  group('view', () {
    late List<(String, MzTreeNode)> shown;
    late MzSelectedRows selected;
    final toggled = <Object>[];
    late MzTableController controller;
    setUp(() {
      shown = _m2Collapsed;
      selected = MzSelectedRows.none;
      toggled.clear();
      controller = MzTableController();
    });
    tearDown(() => controller.dispose());

    MzColumn nameColumn({MzCellEditorBuilder? editor}) => MzColumn(
      id: 'name',
      width: const MzColumnWidth.fixed(200),
      text: (i) => shown[i].$1,
      editor: editor,
    );

    /// The tree over [shown], its rows 40 high; a toggle opens or closes
    /// `src`, and a row selection change is the app's [selected].
    Widget table({
      List<MzColumnNode>? columns,
      MzTableNavigation? navigation,
      MzTableSelection Function(StateSetter setState)? selection,
      MzTableEditing? editing,
      MzTableGestures? gestures,
    }) => StatefulBuilder(
      builder: (context, setState) => MzTable.builder(
        rowCount: shown.length,
        rowKey: (i) => shown[i].$1,
        indexOfRowKey: (key) {
          final at = shown.indexWhere((e) => e.$1 == key);
          return at < 0 ? null : at;
        },
        treeAt: (i) => shown[i].$2,
        columns: columns ?? [nameColumn()],
        controller: controller,
        navigation: navigation ?? (editing == null ? null : _keysOff),
        selection: selection?.call(setState),
        editing: editing,
        gestures: gestures,
        tree: MzTableTree(
          onExpansionChanged: (change) => setState(() {
            toggled.add(change.key);
            shown = identical(shown, _m2Collapsed) ? _m2Expanded : _m2Collapsed;
          }),
        ),
      ),
    );

    MzTableSelection rows(
      StateSetter setState, {
      MzSelectionMode mode = MzSelectionMode.multi,
      MzCheckboxColumn? checkboxColumn,
      MzRowClickSelect selectOnTap = MzRowClickSelect.replace,
    }) => MzTableSelection.rows(
      selected: selected,
      mode: mode,
      checkboxColumn: checkboxColumn,
      selectOnTap: selectOnTap,
      onChanged: (change) =>
          setState(() => selected = change.applyTo(selected)),
    );

    Future<void> pump(
      WidgetTester tester,
      Widget table, {
      TextDirection direction = TextDirection.ltr,
      double width = 300,
    }) => pumpGrouped(
      tester,
      table,
      width: width,
      height: 300,
      direction: direction,
    );

    testWidgets('without a tree column the marker skips the checkbox column', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        await pump(
          tester,
          table(
            columns: [MzColumn.rowNumber(), nameColumn()],
            selection: (setState) =>
                rows(setState, checkboxColumn: const MzCheckboxColumn()),
          ),
          width: 400,
        );
        expect(findToggleLabel('src', expanded: false), findsOneWidget);
        final rects = renderRow(tester, dataRow(0)).debugCellRects;
        // A tap on the name cell's disclosure, past the utility columns.
        await tester.tapAt(Offset(rects['name']!.left + 15, 40 + 20));
        await tester.pump(kDoubleTapTimeout);
        expect(toggled, ['src']);
        expect(selected.contains('src'), isFalse);
      });
    });

    group('a detail marker', () {
      final open = <Object>{};
      setUp(open.clear);

      Widget details({bool checkbox = false}) => StatefulBuilder(
        builder: (context, setState) => MzTable.builder(
          rowCount: 1,
          rowKey: (i) => 'a',
          columns: [
            MzColumn(
              id: 'name',
              width: const MzColumnWidth.fixed(200),
              cellBuilder: (context, cell) => const Text('a'),
            ),
          ],
          selection: checkbox
              ? MzTableSelection.rows(
                  selected: MzSelectedRows.none,
                  onChanged: (_) {},
                  checkboxColumn: const MzCheckboxColumn(),
                )
              : null,
          // The app keeps the open rows.
          rowDetails: MzRowDetails(
            expanded: {...open},
            onExpansionChanged: (change) => setState(
              () => open.contains(change.key)
                  ? open.remove(change.key)
                  : open.add(change.key),
            ),
            builder: (context, index) => Text('detail $index'),
          ),
        ),
      );

      for (final checkbox in [false, true]) {
        testWidgets('in a widget cell shows and toggles'
            '${checkbox ? ', past the checkbox column' : ''}', (tester) async {
          await pump(tester, details(checkbox: checkbox));
          final start = checkbox ? 40.0 : 0.0;
          // 8 text padding, the 16 marker and its 4 gap.
          expect(tester.getTopLeft(find.text('a')).dx, start + 8 + 16 + 4);
          // A tap on the text leaves the detail.
          await tester.tap(find.text('a'));
          await tester.pump(kDoubleTapTimeout);
          expect(find.text('detail 0'), findsNothing);
          await tester.tapAt(Offset(start + 14, 40 + 20));
          await tester.pump(kDoubleTapTimeout);
          expect(find.text('detail 0'), findsOneWidget);
        });
      }

      testWidgets(
        'fit column accounts for rowDetails disclosure marker width',
        (tester) async {
          Future<double> fit({required bool withDetails}) async {
            await pump(
              tester,
              MzTable.builder(
                key: UniqueKey(),
                rowCount: 2,
                rowKey: (i) => i,
                columns: [
                  MzColumn(
                    id: 'name',
                    width: const MzColumnWidth.fit(initial: 40),
                    text: (i) => 'a_long_row_label_$i',
                  ),
                ],
                rowDetails: withDetails
                    ? MzRowDetails(
                        onExpansionChanged: (_) {},
                        builder: (_, i) => Text('d$i'),
                      )
                    : null,
              ),
            );
            await tester.pumpAndSettle();
            return renderRow(tester, dataRow(0)).debugCellRects['name']!.width;
          }

          final plain = await fit(withDetails: false);
          final withToggle = await fit(withDetails: true);
          expect(withToggle - plain, 20);
        },
      );
    });

    testWidgets('a fit column painted as text fits the tree indent and '
        'marker', (tester) async {
      const deep = 'a_rather_long_file.dart';
      Future<double> fit(List<(String, MzTreeNode?)> rows) async {
        await pump(
          tester,
          MzTable.builder(
            key: UniqueKey(),
            rowCount: rows.length,
            treeAt: (i) => rows[i].$2,
            tree: const MzTableTree(),
            columns: [
              MzColumn(
                id: 'name',
                width: const MzColumnWidth.fit(initial: 60),
                text: (i) => rows[i].$1,
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();
        return renderRow(tester, dataRow(0)).debugCellRects['name']!.width;
      }

      final flat = await fit(const [('src', null), (deep, null)]);
      final tree = await fit(const [
        ('src', MzTreeNode(depth: 0, hasChildren: true, expanded: true)),
        ('lib', MzTreeNode(depth: 1, hasChildren: true, expanded: true)),
        (deep, MzTreeNode(depth: 2, hasChildren: false, expanded: false)),
      ]);
      // The file is two levels down: 2 * 16 in.
      expect(tree - flat, 2 * 16);
    });

    testWidgets('the marker stays in its column when a narrow table releases '
        'the pin', (tester) async {
      final app = MzTable.builder(
        rowCount: 1,
        treeAt: (i) =>
            const MzTreeNode(depth: 0, hasChildren: true, expanded: true),
        tree: const MzTableTree(),
        pinning: const MzTablePinning(
          budget: MzPinBudget(minBody: MzPinExtent.pixels(300)),
        ),
        columns: [
          MzColumn.rowNumber(id: '#'),
          for (final (id, pin) in const [
            ('size', MzColumnPin.none),
            ('name', MzColumnPin.leading),
          ])
            MzColumn(
              id: id,
              width: const MzColumnWidth.fixed(150),
              pin: pin,
              text: (_) => id,
            ),
        ],
      );
      // How far the text of [id] begins past its cell's padding.
      double room(String id) {
        final row = renderRow(tester, dataRow(0));
        return row.debugTextRects[id]!.left - row.debugCellRects[id]!.left - 8;
      }

      await pump(tester, app, width: 700);
      expect((room('name'), room('size')), (20, 0));
      await pump(tester, app, width: 380);
      final cells = renderRow(tester, dataRow(0)).debugCellRects;
      expect(cells['size']!.left, lessThan(cells['name']!.left));
      expect((room('name'), room('size')), (20, 0));
    });

    group('with a cell cursor', () {
      /// The tree with a name and a size column, its cursor on `src`'s name.
      Future<void> pumpCells(
        WidgetTester tester, {
        TextDirection direction = TextDirection.ltr,
        MzTableNavigation navigation = const MzTableNavigation.cells(),
      }) async {
        await pump(
          tester,
          table(
            columns: [
              nameColumn(),
              MzColumn(
                id: 'size',
                width: const MzColumnWidth.fixed(80),
                text: (i) => '${shown[i].$1.length}',
              ),
            ],
            navigation: navigation,
          ),
          direction: direction,
        );
        // Focus the table through a row without children, then the parent.
        await tester.tapAt(
          Offset(direction == TextDirection.rtl ? 300 - 30 : 30, 40 + 40 + 20),
        );
        await tester.pump(kDoubleTapTimeout);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(controller.cursor.value?.rowKey, 'src');
        expect(controller.cursor.value?.column, 'name');
      }

      Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pump();
      }

      // The toggle is told with the key only.
      testWidgets("row focus: Right goes to an open branch's first child and "
          'Left back to its parent', (tester) async {
        await pumpCells(
          tester,
          navigation: const MzTableNavigation.cells(
            focusMode: MzCellFocusMode.row,
          ),
        );
        await key(tester, LogicalKeyboardKey.arrowRight);
        expect(toggled, ['src']);
        await key(tester, LogicalKeyboardKey.arrowRight);
        expect(controller.cursor.value?.rowKey, 'b.dart');
        await key(tester, LogicalKeyboardKey.arrowLeft);
        expect(controller.cursor.value?.rowKey, 'src');
        expect(toggled, ['src']);
      });

      testWidgets('row focus in right-to-left text: Left expands', (
        tester,
      ) async {
        await pumpCells(
          tester,
          direction: TextDirection.rtl,
          navigation: const MzTableNavigation.cells(
            focusMode: MzCellFocusMode.row,
          ),
        );
        await key(tester, LogicalKeyboardKey.arrowLeft);
        expect(toggled, ['src']);
      });

      testWidgets('cell focus: on the tree column, an arrow that opens or '
          'closes the row does, else it moves', (tester) async {
        await pumpCells(tester);
        await key(tester, LogicalKeyboardKey.arrowRight);
        expect(toggled, ['src']);
        expect(controller.cursor.value?.column, 'name');
        // Open: Right moves on, and the size column does not fold.
        await key(tester, LogicalKeyboardKey.arrowRight);
        expect(controller.cursor.value?.column, 'size');
        await key(tester, LogicalKeyboardKey.arrowLeft);
        expect(controller.cursor.value?.column, 'name');
        expect(toggled, ['src']);
        await key(tester, LogicalKeyboardKey.arrowLeft);
        expect(toggled, ['src', 'src']);
        expect(controller.cursor.value?.rowKey, 'src');
        expect(controller.cursor.value?.column, 'name');
      });
    });

    // The disclosure (the indent and the marker before the text) is a
    // control, as the selection checkbox: a click there toggles the branch
    // at once and nothing else.
    testWidgets('a double click that edits a branch name leaves the branch', (
      tester,
    ) async {
      final doubled = <int>[];
      await pump(
        tester,
        table(
          navigation: const MzTableNavigation.rows(),
          gestures: MzTableGestures(
            onRowDoubleTap: (tap) {
              doubled.add(tap.index);
              return .forwarded;
            },
          ),
        ),
      );
      const at = Offset(80, 40 + 20);
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(doubled, [0]);
      expect(toggled, isEmpty);
    });

    for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
      testWidgets('with a double tap set, the disclosure does not wait '
          '(${kind.name})', (tester) async {
        final doubled = <int>[];
        final tapped = <int>[];
        await pump(
          tester,
          table(
            gestures: MzTableGestures(
              onRowTap: (tap) {
                tapped.add(tap.index);
                return .forwarded;
              },
              onRowDoubleTap: (tap) {
                doubled.add(tap.index);
                return .forwarded;
              },
            ),
          ),
        );
        const at = Offset(15, 40 + 20);
        await tester.tapAt(at, kind: kind);
        await tester.pump();
        expect(toggled, ['src']);
        // A control's click is not the row's tap.
        expect(tapped, isEmpty);
        await tester.pump(const Duration(milliseconds: 40));
        await tester.tapAt(at, kind: kind);
        await tester.pump();
        expect(toggled, ['src', 'src']);
        await tester.pumpAndSettle();
        expect(doubled, isEmpty);
        // The row's text still hears a double tap.
        const text = Offset(80, 40 + 20);
        await tester.tapAt(text, kind: kind);
        await tester.pump(const Duration(milliseconds: 40));
        await tester.tapAt(text, kind: kind);
        await tester.pumpAndSettle();
        expect(doubled, [0]);
        expect(toggled, hasLength(2));
      });
    }

    for (final mode in [MzSelectionMode.multi, MzSelectionMode.single]) {
      for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
        testWidgets('${mode.name} selection: a click on the disclosure only '
            'toggles (${kind.name})', (tester) async {
          final tapped = <int>[];
          final cellTapped = <int>[];
          await pump(
            tester,
            table(
              navigation: const MzTableNavigation.rows(),
              selection: (setState) => rows(setState, mode: mode),
              gestures: MzTableGestures(
                onRowTap: (tap) {
                  tapped.add(tap.index);
                  return .forwarded;
                },
                onCellTap: (tap) {
                  cellTapped.add(tap.index);
                  return .forwarded;
                },
              ),
            ),
          );
          const marker = Offset(15, 40 + 20);
          await tester.tapAt(marker, kind: kind);
          await tester.pump(kDoubleTapTimeout);
          expect(toggled, ['src']);
          expect(selected.contains('src'), isFalse);
          expect(tapped, isEmpty);
          expect(cellTapped, isEmpty);
          // The row focus still moves there, for the keys.
          expect(controller.cursor.value?.rowKey, 'src');
          await tester.tapAt(marker, kind: kind);
          await tester.pump(kDoubleTapTimeout);
          expect(toggled, hasLength(2));
          expect(selected.contains('src'), isFalse);
          // The name: the row's click.
          await tester.tapAt(const Offset(120, 40 + 20), kind: kind);
          await tester.pump(kDoubleTapTimeout);
          expect(toggled, hasLength(2));
          expect(selected.contains('src'), isTrue);
          expect(tapped, [0]);
          expect(cellTapped, [0]);
          // A leaf has no disclosure: a click at its start is the row's.
          await tester.tapAt(const Offset(15, 40 + 40 + 20), kind: kind);
          await tester.pump(kDoubleTapTimeout);
          expect(toggled, hasLength(2));
          expect(tapped, [0, 1]);
        });
      }
    }

    testWidgets('with range selection, a press on the disclosure selects no '
        'cell', (tester) async {
      await pump(
        tester,
        table(selection: (_) => const MzTableSelection.cells()),
      );
      await tester.tapAt(
        const Offset(15, 40 + 20),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kDoubleTapTimeout);
      expect(toggled, ['src']);
      expect(controller.range.ranges, isEmpty);
      // The name: a press there selects the cell.
      await tester.tapAt(
        const Offset(120, 40 + 20),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kDoubleTapTimeout);
      expect(toggled, hasLength(1));
      expect(controller.range.ranges, isNotEmpty);
    });

    // In an editable tree the disclosure is a control too: a click there
    // toggles and neither focuses nor edits the cell, so a double click
    // toggles twice and opens no editor (a click on the name still edits).
    for (final (name, navigation, mode) in [
      ('cell navigation', true, MzEditMode.cell),
      ('cell navigation, row edits', true, MzEditMode.row),
      ('no navigation', false, MzEditMode.cell),
    ]) {
      for (final direction in TextDirection.values) {
        testWidgets('editable ($name, ${direction.name}): a double click on '
            'the disclosure toggles twice and opens no editor', (tester) async {
          await pump(
            tester,
            table(
              columns: [nameColumn(editor: textEditor)],
              navigation: navigation
                  ? const MzTableNavigation.cells()
                  : _keysOff,
              editing: MzTableEditing(mode: mode),
            ),
            direction: direction,
          );
          final rtl = direction == TextDirection.rtl;
          double x(double fromStart) => rtl ? 300 - fromStart : fromStart;
          final disclosure = Offset(x(15), 40 + 20);
          await tester.tapAt(disclosure, kind: PointerDeviceKind.mouse);
          await tester.pump(const Duration(milliseconds: 50));
          await tester.tapAt(disclosure, kind: PointerDeviceKind.mouse);
          await tester.pumpAndSettle();
          expect(toggled, ['src', 'src']);
          expect(editorField, findsNothing);
          // The name itself still edits: a click (and, navigating, the
          // focusing click first).
          final text = Offset(x(80), 40 + 20);
          await tester.tapAt(text, kind: PointerDeviceKind.mouse);
          await tester.pump(kDoubleTapTimeout);
          if (navigation) {
            await tester.tapAt(text, kind: PointerDeviceKind.mouse);
            await tester.pump(kDoubleTapTimeout);
          }
          await tester.pumpAndSettle();
          expect(editorField, findsOneWidget);
          expect(toggled, hasLength(2));
        });
      }
    }

    testWidgets(
      'MzTreeNode & MzTableTree equality/diagnostics, negative/NaN depth and '
      'indent clamp safely (#84), and trailingScrollArea column ordering',
      (tester) async {
        const n1 = MzTreeNode(depth: 2, hasChildren: true, expanded: true);
        const n2 = MzTreeNode(depth: 2, hasChildren: true, expanded: true);
        expect(n1, n2);
        expect(n1.hashCode, n2.hashCode);
        expect(n1.toString(), contains('MzTreeNode'));

        const t1 = MzTableTree(column: 'name', indent: 20);
        const t2 = MzTableTree(column: 'name', indent: 20);
        expect(t1, t2);
        expect(t1.hashCode, t2.hashCode);
        expect(t1.toDiagnosticsNode().toStringDeep(), contains('indent'));

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 200,
                child: MzTable.builder(
                  rowCount: 2,
                  rowKey: (i) => i,
                  tree: const MzTableTree(indent: double.nan),
                  treeAt: (i) => MzTreeNode(
                    depth: i == 0 ? 0 : 1,
                    hasChildren: i == 0,
                    expanded: i == 0,
                  ),
                  pinning: const MzTablePinning(
                    trailingExtent: MzPinExtent.pixels(100),
                  ),
                  columns: [
                    MzColumn(
                      id: 't',
                      pin: MzColumnPin.trailingScrollArea,
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 't$i',
                    ),
                    MzColumn(
                      id: 'a',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 'a$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    test('MzTreeNode isLastSibling and ancestorLines preserve defaults', () {
      const legacy = MzTreeNode(depth: 1, hasChildren: true, expanded: false);
      expect(legacy.isLastSibling, isFalse);
      expect(legacy.ancestorLines, isNull);
      expect(
        legacy.toTreeItemInfo(),
        const MzTreeItemInfo(depth: 1, hasChildren: true),
      );

      const rich = MzTreeNode(
        depth: 2,
        hasChildren: false,
        expanded: false,
        isLastSibling: true,
        ancestorLines: [true, false],
      );
      expect(rich.copyWith(isLastSibling: false).isLastSibling, isFalse);
      expect(rich, isNot(legacy));
    });

    testWidgets(
      'MzTableTree.guides paints solid, dashed, rounded & custom clipped',
      (tester) async {
        const lineColor = Color(0xff64748b);
        final nodes = [
          (
            'root',
            const MzTreeNode(depth: 0, hasChildren: true, expanded: true),
          ),
          (
            'folder',
            const MzTreeNode(
              depth: 1,
              hasChildren: true,
              expanded: true,
              ancestorLines: [true],
            ),
          ),
          (
            'leaf',
            const MzTreeNode(
              depth: 2,
              hasChildren: false,
              expanded: false,
              isLastSibling: true,
              ancestorLines: [true, false],
            ),
          ),
        ];

        Future<void> pumpWithGuides(MzTreeGuides guides) async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 320,
                  height: 240,
                  child: MzTableTheme(
                    data: const MzTableThemeData(
                      headerTheme: MzTableRowThemeData(height: 40),
                      dataRowHeight: 40,
                    ),
                    child: MzTable.builder(
                      rowCount: nodes.length,
                      rowKey: (i) => nodes[i].$1,
                      treeAt: (i) => i == 0
                          ? nodes[i].$2.copyWith(connectsToNext: true)
                          : nodes[i].$2,
                      tree: MzTableTree(guides: guides),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(220),
                          text: (i) => nodes[i].$1,
                        ),
                        MzColumn(
                          id: 'meta',
                          width: const MzColumnWidth.fixed(100),
                          text: (i) => 'm$i',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        await pumpWithGuides(const MzTreeGuides.solid(color: lineColor));
        final row1 = renderRow(tester, dataRow(1));
        final row2 = renderRow(tester, dataRow(2));
        expect(
          row1.childCount,
          0,
          reason: 'painted cell must have zero widget wrappers',
        );
        expect(row1, paints..line(color: lineColor));
        expect(row2, paints..line(color: lineColor));

        await pumpWithGuides(const MzTreeGuides.rounded(color: lineColor));
        expect(renderRow(tester, dataRow(2)), paints..path(color: lineColor));

        await pumpWithGuides(const MzTreeGuides.dashed(color: lineColor));
        expect(renderRow(tester, dataRow(1)), paints..path(color: lineColor));

        var customCalls = 0;
        await pumpWithGuides(
          MzTreeGuides.custom(
            painter: (canvas, gutterRect, details) {
              customCalls++;
              canvas.drawCircle(
                gutterRect.centerLeft,
                3,
                Paint()..color = lineColor,
              );
            },
          ),
        );
        expect(customCalls, greaterThanOrEqualTo(3));
        expect(renderRow(tester, dataRow(1)), paints..circle(color: lineColor));
      },
    );

    testWidgets('guides that name no color take that of the theme', (
      tester,
    ) async {
      const nodes = [
        MzTreeNode(
          depth: 0,
          hasChildren: true,
          expanded: true,
          connectsToNext: true,
        ),
        MzTreeNode(
          depth: 1,
          hasChildren: false,
          expanded: false,
          isLastSibling: true,
        ),
      ];
      Future<Color?> shown({
        MzTreeGuides? own,
        MzTableToggleThemeData? toggles,
        MzTableTokens tokens = MzTableTokens.fallback,
      }) async {
        final theme = MzTableThemeData.fromTokens(tokens);
        await tester.pumpWidget(
          MaterialApp(
            home: MzTableTheme(
              data: toggles == null
                  ? theme
                  : theme.copyWith(toggleTheme: toggles),
              child: MzTable.builder(
                rowCount: nodes.length,
                rowKey: (i) => i,
                treeAt: (i) => nodes[i],
                tree: MzTableTree(guides: own),
                columns: [MzColumn(id: 'name', text: (i) => 'n$i')],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        return renderRow(tester, dataRow(1)).treeGuides?.color;
      }

      const green = Color(0xff00aa00);
      const blue = Color(0xff0000ff);
      for (final tokens in [
        MzTableTokens.fallback,
        MzTableTokens.fallbackDark,
      ]) {
        for (final (own, inTheme, color) in [
          (const MzTreeGuides.rounded(), null, tokens.colors.outline),
          (const MzTreeGuides.rounded(color: blue), null, blue),
          (null, const MzTreeGuides.rail(), green),
          (null, const MzTreeGuides.rail(color: blue), blue),
          (const MzTreeGuides.solid(), const MzTreeGuides.rail(), green),
        ]) {
          expect(
            await shown(
              own: own,
              tokens: tokens,
              toggles: inTheme == null
                  ? null
                  : MzTableToggleThemeData(guides: inTheme, guideColor: green),
            ),
            color,
            reason: '$own in $inTheme',
          );
        }
      }
    });

    testWidgets(
      'guides mirror in RTL, clip to scrolled/pinned columns, and inherit theme defaults',
      (tester) async {
        const themeLine = Color(0xff0284c7);
        final nodes = [
          (
            'root',
            const MzTreeNode(depth: 0, hasChildren: true, expanded: true),
          ),
          (
            'child',
            const MzTreeNode(
              depth: 1,
              hasChildren: false,
              expanded: false,
              isLastSibling: true,
            ),
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Directionality(
                textDirection: TextDirection.rtl,
                child: SizedBox(
                  width: 220,
                  height: 200,
                  child: MzTableTheme(
                    data: const MzTableThemeData(
                      headerTheme: MzTableRowThemeData(height: 40),
                      dataRowHeight: 40,
                      toggleTheme: MzTableToggleThemeData(
                        guideColor: themeLine,
                        guideStrokeWidth: 2,
                        guides: MzTreeGuides.solid(),
                      ),
                    ),
                    child: MzTable.builder(
                      rowCount: nodes.length,
                      rowKey: (i) => nodes[i].$1,
                      treeAt: (i) => i == 0
                          ? nodes[i].$2.copyWith(connectsToNext: true)
                          : nodes[i].$2,
                      tree: const MzTableTree(column: 'treeCol'),
                      columns: [
                        MzColumn(
                          id: 'pinned',
                          pin: MzColumnPin.leading,
                          width: const MzColumnWidth.fixed(60),
                          text: (i) => 'p$i',
                        ),
                        MzColumn(
                          id: 'treeCol',
                          width: const MzColumnWidth.fixed(160),
                          text: (i) => nodes[i].$1,
                        ),
                        MzColumn(
                          id: 'extra',
                          width: const MzColumnWidth.fixed(200),
                          text: (i) => 'e$i',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        // Theme guides turn on cleanly without explicit MzTableTree.guides,
        // inheriting theme.toggleTheme.guideColor & strokeWidth!
        expect(
          renderRow(tester, dataRow(1)),
          paints..line(color: themeLine, strokeWidth: 2),
        );

        // Scroll body horizontally off-viewport -> clipped cleanly.
        MzSliverTable.horizontalPositionOf(tester.element(dataRow(1)))!
            .jumpTo(180);
        await tester.pump();
        expect(
          renderRow(tester, dataRow(1)),
          isNot(paints..line(color: themeLine)),
        );
      },
    );

    testWidgets(
      'zero-widget guide interaction (onGuideTap, onGuideHover, glow) fires '
      'with 0 rebuilds and 0 leaks',
      (tester) async {
        const hoverColor = Color(0xfff59e0b);
        const glowColor = Color(0xff38bdf8);
        final taps = <(int, int)>[];
        final hovers = <(int?, int?)>[];
        var builds = 0;

        final nodes = [
          (
            'root',
            const MzTreeNode(depth: 0, hasChildren: true, expanded: true),
          ),
          (
            'branch',
            const MzTreeNode(
              depth: 1,
              hasChildren: true,
              expanded: true,
              ancestorLines: [true],
            ),
          ),
          (
            'leaf',
            const MzTreeNode(
              depth: 2,
              hasChildren: false,
              expanded: false,
              isLastSibling: true,
              ancestorLines: [true, false],
            ),
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 300,
                  height: 240,
                  child: MzTableTheme(
                    data: const MzTableThemeData(
                      headerTheme: MzTableRowThemeData(height: 40),
                      dataRowHeight: 40,
                    ),
                    child: MzTable.builder(
                      rowCount: nodes.length,
                      rowKey: (i) => nodes[i].$1,
                      treeAt: (i) => i == 0
                          ? nodes[i].$2.copyWith(connectsToNext: true)
                          : nodes[i].$2,
                      tree: MzTableTree(
                        guides: MzTreeGuides.rail(
                          indent: 20,
                          color: const Color(0xff94a3b8),
                          hoverColor: hoverColor,
                          highlight: const MzTreeGuideHighlight(
                            direction: MzTreeGlowDirection.bidirectional,
                            glowColor: glowColor,
                            blurRadius: 4,
                            duration: Duration(milliseconds: 500),
                          ),
                          onGuideTap: (index, level) =>
                              taps.add((index, level)),
                          onGuideHover: (index, level) =>
                              hovers.add((index, level)),
                        ),
                      ),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(240),
                          text: (i) {
                            builds++;
                            return nodes[i].$1;
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final initialBuilds = builds;

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);

        // Tap ancestor rail 0 on row 2 ('leaf' at y = 40 + 80 + 20 = 140;
        // padding 8).
        await mouse.down(const Offset(18, 140));
        await mouse.up();
        await tester.pump();
        expect(taps, [(2, 0)]);

        await mouse.moveTo(const Offset(38, 140)); // rail 1 on row 2
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(hovers.last, (2, 1));
        expect(
          builds,
          initialBuilds,
          reason: 'hover/glow must not rebuild rows',
        );

        await mouse.moveTo(const Offset(500, 500));
        await tester.pump();
        expect(hovers.last, (null, null));
      },
    );

    testWidgets(
      'repaint hook & continuous resting gradient repaint rows with 0 rebuilds',
      (tester) async {
        final repaint = ValueNotifier<int>(0);
        addTearDown(repaint.dispose);
        var paintsCount = 0;
        var builds = 0;

        final nodes = [
          (
            'root',
            const MzTreeNode(depth: 0, hasChildren: true, expanded: true),
          ),
          (
            'child',
            const MzTreeNode(
              depth: 1,
              hasChildren: false,
              expanded: false,
              isLastSibling: true,
            ),
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 200,
                child: MzTable.builder(
                  rowCount: nodes.length,
                  rowKey: (i) => nodes[i].$1,
                  treeAt: (i) => nodes[i].$2,
                  tree: MzTableTree(
                    guides: MzTreeGuides.custom(
                      repaint: repaint,
                      painter: (canvas, gutterRect, details) {
                        paintsCount++;
                        details.guides.paintDefault(
                          canvas,
                          gutterRect,
                          details,
                        );
                      },
                    ),
                  ),
                  columns: [
                    MzColumn(
                      id: 'name',
                      width: const MzColumnWidth.fixed(220),
                      text: (i) {
                        builds++;
                        return nodes[i].$1;
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final beforePaints = paintsCount;
        final beforeBuilds = builds;
        repaint.value++;
        await tester.pump();
        expect(paintsCount, greaterThan(beforePaints));
        expect(builds, beforeBuilds);

        // Continuous resting gradient shader disposes cleanly without leaks.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 200,
                child: MzTable.builder(
                  rowCount: nodes.length,
                  rowKey: (i) => nodes[i].$1,
                  treeAt: (i) => nodes[i].$2,
                  tree: const MzTableTree(
                    guides: MzTreeGuides.rounded(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xff38bdf8), Color(0xff818cf8)],
                      ),
                    ),
                  ),
                  columns: [
                    MzColumn(
                      id: 'name',
                      width: const MzColumnWidth.fixed(220),
                      text: (i) => nodes[i].$1,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        expect(renderRow(tester, dataRow(1)), paints..path());

        // Combinable dashed + rounded elbows + conditional alwaysGlowWhen +
        // scrolled continuous resting gradient across multiple viewport bands.
        final tall = List<(String, MzTreeNode)>.generate(
          36,
          (i) => i == 0
              ? (
                  'Root',
                  const MzTreeNode(depth: 0, hasChildren: true, expanded: true),
                )
              : (
                  'Node $i',
                  MzTreeNode(
                    depth: i % 3 == 1 ? 1 : 2,
                    hasChildren: i % 3 == 1,
                    expanded: i % 3 == 1,
                    isLastSibling: i == 35,
                    ancestorLines: i % 3 == 1 ? const [] : const [true],
                  ),
                ),
        );
        final vScroll = ScrollController();
        addTearDown(vScroll.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 240,
                child: MzTable.builder(
                  rowCount: tall.length,
                  rowKey: (i) => tall[i].$1,
                  treeAt: (i) => tall[i].$2,
                  verticalDetails: ScrollableDetails.vertical(
                    controller: vScroll,
                  ),
                  tree: MzTableTree(
                    guides: MzTreeGuides.dashed(
                      cornerRadius: 6,
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xff06b6d4), Color(0xffec4899)],
                      ),
                      highlight: MzTreeGuideHighlight(
                        glowColor: const Color(0xffffffff),
                        duration: const Duration(milliseconds: 300),
                        alwaysGlowWhen: (i, info) =>
                            info.hasChildren && info.depth > 0,
                      ),
                    ),
                  ),
                  columns: [
                    MzColumn(
                      id: 'name',
                      width: const MzColumnWidth.fixed(220),
                      text: (i) => tall[i].$1,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        // Scroll deep into odd viewport band to exercise mirrored gradient.
        vScroll.jumpTo(320);
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'activeIndex branch span, behindItems/aboveItems widget cells, dynamic '
      'glow lifecycle, clearHover, theme indent fallback, thread/rail '
      'alwaysGlowWhen, null treeAt rows, and MzTreeNode.copyWith',
      (tester) async {
        // 1. MzTreeNode.copyWith & equality on isLastSibling / ancestorLines.
        const baseNode = MzTreeNode(
          depth: 2,
          hasChildren: true,
          expanded: true,
          ancestorLines: [true, false],
        );
        expect(baseNode.copyWith(), equals(baseNode));
        expect(baseNode.copyWith(isLastSibling: true), isNot(equals(baseNode)));
        expect(
          baseNode.copyWith(ancestorLines: const [true, true]),
          isNot(equals(baseNode)),
        );

        final nodes = <(String, MzTreeNode?)>[
          ('nullRow', null),
          (
            'root',
            const MzTreeNode(depth: 0, hasChildren: true, expanded: true),
          ),
          (
            'branch',
            const MzTreeNode(
              depth: 1,
              hasChildren: true,
              expanded: true,
              ancestorLines: [true],
            ),
          ),
          (
            'leafA',
            const MzTreeNode(
              depth: 2,
              hasChildren: false,
              expanded: false,
              ancestorLines: [true, true],
            ),
          ),
          (
            'leafB',
            const MzTreeNode(
              depth: 2,
              hasChildren: false,
              expanded: false,
              isLastSibling: true,
              ancestorLines: [true, false],
            ),
          ),
        ];

        final hovers = <(int?, int?)>[];
        Widget buildTable({
          MzTreeGuides? guides,
          double treeIndent = 20,
          double? themeIndent,
          bool widgetCell = false,
          int? rowCountOverride,
        }) => MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              height: 260,
              child: MzTableTheme(
                data: MzTableThemeData(
                  toggleTheme: MzTableToggleThemeData(indent: themeIndent),
                ),
                child: MzTable.builder(
                  rowCount: rowCountOverride ?? nodes.length,
                  rowKey: (i) => nodes[i].$1,
                  treeAt: (i) => nodes[i].$2,
                  tree: MzTableTree(indent: treeIndent, guides: guides),
                  columns: [
                    if (widgetCell)
                      MzColumn(
                        id: 'name',
                        width: const MzColumnWidth.fixed(220),
                        cellBuilder: (context, cell) =>
                            Text(nodes[cell.row].$1),
                      )
                    else
                      MzColumn(
                        id: 'name',
                        width: const MzColumnWidth.fixed(220),
                        text: (i) => nodes[i].$1,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );

        // 2. Start with guides == null, then enable guides dynamically on the
        // same mounted rows -> exercises bindScope guideHoverChanged /
        // guideGlowChanged, behindItems paintOrder, activeIndex span,
        // resting gradient cache hit on repaint, and invalid treeIndent
        // fallback to toggleTheme.indent.
        final repaintGrad = ValueNotifier<int>(0);
        addTearDown(repaintGrad.dispose);
        await tester.pumpWidget(buildTable());
        await tester.pumpWidget(
          buildTable(
            treeIndent: 0,
            themeIndent: 22,
            guides: MzTreeGuides.solid(
              color: const Color(0xff94a3b8),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xff06b6d4), Color(0xffec4899)],
              ),
              hoverStrokeWidth: 2.5,
              activeStrokeWidth: 3,
              activeColor: const Color(0xff2563eb),
              activeIndex: 3,
              activeLevel: 1,
              paintOrder: MzTreeGuidePaintOrder.behindItems,
              repaint: repaintGrad,
              onGuideHover: (i, l) => hovers.add((i, l)),
              highlight: const MzTreeGuideHighlight(
                glowColor: Color(0xff38bdf8),
                duration: Duration(milliseconds: 400),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        // Repaint same row with same gradient + band rect -> hits shader cache.
        repaintGrad.value++;
        await tester.pump();
        // Change activeIndex while highlight is unchanged (covers activeChanged
        // restart branch in _syncGuideGlow).
        await tester.pumpWidget(
          buildTable(
            treeIndent: 0,
            themeIndent: 22,
            guides: MzTreeGuides.solid(
              color: const Color(0xff94a3b8),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xff06b6d4), Color(0xffec4899)],
              ),
              activeColor: const Color(0xff2563eb),
              activeIndex: 4,
              activeLevel: 1,
              paintOrder: MzTreeGuidePaintOrder.behindItems,
              repaint: repaintGrad,
              onGuideHover: (i, l) => hovers.add((i, l)),
              highlight: const MzTreeGuideHighlight(
                glowColor: Color(0xff38bdf8),
                duration: Duration(milliseconds: 400),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        // Change activeIndex and highlight duration (restarts sweep & updates
        // controller duration), plus test traceOnHover/traceOnActive == false.
        await tester.pumpWidget(
          buildTable(
            treeIndent: 0,
            guides: MzTreeGuides.solid(
              color: const Color(0xff94a3b8),
              hoverStrokeWidth: 2.5,
              activeStrokeWidth: 3,
              activeIndex: 2,
              activeLevel: 0,
              onGuideHover: (i, l) => hovers.add((i, l)),
              highlight: const MzTreeGuideHighlight(
                glowColor: Color(0xff38bdf8),
                traceOnHover: false,
                traceOnActive: false,
                duration: Duration(milliseconds: 200),
              ),
            ),
          ),
        );
        await tester.pump();

        // Hover row 3, then shrink rowCount so row 3 unmounts and calls
        // clearHover(3) while _guideHover.index == 3.
        await tester.pumpWidget(
          buildTable(
            guides: MzTreeGuides.solid(
              color: const Color(0xff94a3b8),
              hoverColor: const Color(0xfff59e0b),
              activeIndex: 2,
              onGuideHover: (i, l) => hovers.add((i, l)),
              highlight: const MzTreeGuideHighlight(
                glowColor: Color(0xff38bdf8),
                duration: Duration(milliseconds: 300),
              ),
            ),
          ),
        );
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        final row3Box = tester.getRect(dataRow(3));
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(row3Box.centerLeft + const Offset(24, 0));
        await tester.pump(const Duration(milliseconds: 50));
        expect(hovers.last.$1, 3);

        // Removing row 3 triggers clearHover(3) -> clears _guideHover to null.
        await tester.pumpWidget(
          buildTable(
            rowCountOverride: 3,
            guides: MzTreeGuides.solid(
              color: const Color(0xff94a3b8),
              hoverColor: const Color(0xfff59e0b),
              onGuideHover: (i, l) => hovers.add((i, l)),
            ),
          ),
        );
        await tester.pump();
        expect(hovers.last, (null, null));

        // 3. Widget cell with default aboveItems paintOrder (covers widget-cell
        // guide pass) + thread & rail styles with alwaysGlowWhen (covers
        // _selfLevelBits for thread, rail, and depth 0).
        for (final guides in [
          MzTreeGuides.thread(
            color: const Color(0xff94a3b8),
            highlight: MzTreeGuideHighlight(
              glowColor: const Color(0xff38bdf8),
              duration: const Duration(milliseconds: 250),
              alwaysGlowWhen: (i, info) => true,
            ),
          ),
          MzTreeGuides.rail(
            color: const Color(0xff94a3b8),
            highlight: MzTreeGuideHighlight(
              glowColor: const Color(0xff38bdf8),
              duration: const Duration(milliseconds: 250),
              alwaysGlowWhen: (i, info) => true,
            ),
          ),
          MzTreeGuides.custom(
            color: const Color(0xff94a3b8),
            highlight: MzTreeGuideHighlight(
              glowColor: const Color(0xff38bdf8),
              duration: const Duration(milliseconds: 250),
              alwaysGlowWhen: (i, info) => info.depth == 0,
            ),
            painter: MzTreeGuides.paintDefaultGuides,
          ),
        ]) {
          await tester.pumpWidget(buildTable(widgetCell: true, guides: guides));
          await tester.pump(const Duration(milliseconds: 60));
          expect(tester.takeException(), isNull);
        }

        // Remove highlight completely -> disposes _guideGlow cleanly.
        await tester.pumpWidget(buildTable(guides: const MzTreeGuides.solid()));
        await tester.pump();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'gradient tree guides do not leak shader onto subsequent row borders',
      (tester) async {
        const dividerColor = Color(0xff123456);
        final nodes = [
          (
            'root',
            const MzTreeNode(depth: 0, hasChildren: true, expanded: true),
          ),
          (
            'child',
            const MzTreeNode(
              depth: 1,
              hasChildren: false,
              expanded: false,
              isLastSibling: true,
              ancestorLines: [false],
            ),
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 200,
                child: MzTableTheme(
                  data: const MzTableThemeData(
                    headerTheme: MzTableRowThemeData(height: 40),
                    dataRowHeight: 40,
                    border: MzTableBorder.all(BorderSide(color: dividerColor)),
                  ),
                  child: MzTable.builder(
                    rowCount: nodes.length,
                    rowKey: (i) => nodes[i].$1,
                    treeAt: (i) => nodes[i].$2,
                    tree: const MzTableTree(
                      guides: MzTreeGuides.solid(
                        gradient: LinearGradient(
                          colors: [Color(0xffff0000), Color(0xff0000ff)],
                        ),
                      ),
                    ),
                    columns: [
                      MzColumn(
                        id: 'tree',
                        width: const MzColumnWidth.fixed(150),
                        text: (i) => nodes[i].$1,
                      ),
                      MzColumn(
                        id: 'other',
                        width: const MzColumnWidth.fixed(150),
                        text: (i) => 'val$i',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        // Record the row's painted lines directly and verify the column
        // divider painted AFTER the tree column has shader == null.
        final rowBox = renderRow(tester, dataRow(1));
        final paintsSeen = <Paint>[];
        final recorder = _RecordingCanvas(paintsSeen);
        final layer = ContainerLayer();
        addTearDown(layer.dispose);
        final context = _RecordingPaintingContext(
          layer,
          recorder,
          Offset.zero & rowBox.size,
        );
        rowBox.paint(context, Offset.zero);

        final dividerPaints = paintsSeen.where(
          (p) => p.color.toARGB32() == dividerColor.toARGB32(),
        );
        expect(dividerPaints, isNotEmpty);
        for (final p in dividerPaints) {
          expect(p.shader, isNull);
        }
      },
    );

    testWidgets(
      'hover-triggered guide glow is live on first hover without table rebuild',
      (tester) async {
        final nodes = [
          (
            'root',
            const MzTreeNode(depth: 0, hasChildren: true, expanded: true),
          ),
          (
            'child',
            const MzTreeNode(
              depth: 1,
              hasChildren: false,
              expanded: false,
              isLastSibling: true,
              ancestorLines: [false],
            ),
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 300,
                  height: 200,
                  child: MzTableTheme(
                    data: const MzTableThemeData(
                      headerTheme: MzTableRowThemeData(height: 40),
                      dataRowHeight: 40,
                    ),
                    child: MzTable.builder(
                      rowCount: nodes.length,
                      rowKey: (i) => nodes[i].$1,
                      treeAt: (i) => i == 0
                          ? nodes[i].$2.copyWith(connectsToNext: true)
                          : nodes[i].$2,
                      tree: const MzTableTree(
                        guides: MzTreeGuides.solid(
                          hoverColor: Color(0xfff59e0b),
                          highlight: MzTreeGuideHighlight(
                            glowColor: Color(0xff38bdf8),
                            duration: Duration(milliseconds: 400),
                          ),
                        ),
                      ),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(240),
                          text: (i) => nodes[i].$1,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final row1 = renderRow(tester, dataRow(1));
        // Eagerly bound animation exists immediately (stopped while idle).
        expect(row1.treeGuideGlow, isNotNull);
        expect(row1.treeGuideGlow!.value, 0.0);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        // Hover row 1 for the very first time (no table rebuild occurs).
        await mouse.moveTo(tester.getRect(dataRow(1)).center);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(row1.treeGuideGlow!.value, greaterThan(0.0));
      },
    );

    testWidgets('a guide glow sweeps anew for another line or another look, '
        'and for nothing else', (tester) async {
      const look = MzTreeGuideHighlight(duration: Duration(milliseconds: 400));
      Future<void> pump(
        MzTreeGuideHighlight highlight, {
        int active = 1,
        int level = 0,
        Color color = const Color(0xff94a3b8),
      }) => tester.pumpWidget(
        MaterialApp(
          home: MzTable.builder(
            rowCount: 3,
            rowKey: (i) => i,
            treeAt: (i) => MzTreeNode(
              depth: i == 0 ? 0 : 1,
              hasChildren: i == 0,
              expanded: i == 0,
            ),
            tree: MzTableTree(
              guides: MzTreeGuides.solid(
                color: color,
                activeIndex: active,
                activeLevel: level,
                highlight: highlight,
              ),
            ),
            columns: [
              MzColumn(
                id: 'name',
                width: const MzColumnWidth.fixed(240),
                text: (i) => 'row $i',
              ),
            ],
          ),
        ),
      );
      double glow() => renderRow(tester, dataRow(1)).treeGuideGlow!.value;
      Future<void> finish() async {
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        expect(glow(), 1);
      }

      await pump(look);
      expect(glow(), 0);
      await finish();
      // An application makes its settings anew as it builds.
      await pump(look.copyWith(alwaysGlowWhen: (_, _) => false));
      expect(glow(), 1, reason: 'the same look');
      await pump(look, color: const Color(0xff2563eb));
      expect(glow(), 1, reason: 'the color of the lines');

      for (final other in [
        look.copyWith(traceOnHover: false),
        look.copyWith(effect: MzTreeGlowEffect.values.last),
        look.copyWith(direction: MzTreeGlowDirection.values.last),
        look.copyWith(glowColor: const Color(0xff38bdf8)),
        look.copyWith(blurRadius: 3),
        look.copyWith(pulseLength: 0.5),
      ]) {
        await pump(other);
        expect(glow(), 0, reason: '$other');
        await finish();
        await pump(look);
        expect(glow(), 0, reason: 'back from $other');
        await finish();
      }

      await pump(look, active: 2);
      expect(glow(), 0, reason: 'another active row');
      await finish();
      await pump(look, active: 2, level: 1);
      expect(glow(), 0, reason: 'another active level');
      await finish();

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      for (final row in [1, 2]) {
        await mouse.moveTo(tester.getRect(dataRow(row)).center);
        await tester.pump();
        expect(glow(), 0, reason: 'the mouse over row $row');
        await finish();
      }
    });

    testWidgets('canonical indent syncs disclosure lead with guides.indent and '
        'disclosure chevron beats onGuideTap (including depth-0 thread tap)', (
      tester,
    ) async {
      final expanded = <Object?>[];
      final guideTaps = <(int, int)>[];
      final nodes = [
        ('root', const MzTreeNode(depth: 0, hasChildren: true, expanded: true)),
        (
          'branch',
          const MzTreeNode(
            depth: 1,
            hasChildren: true,
            expanded: true,
            ancestorLines: [true],
          ),
        ),
        (
          'leaf',
          const MzTreeNode(
            depth: 2,
            hasChildren: false,
            expanded: false,
            isLastSibling: true,
            ancestorLines: [true, false],
          ),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 240,
                child: MzTableTheme(
                  data: const MzTableThemeData(
                    headerTheme: MzTableRowThemeData(height: 40),
                    dataRowHeight: 40,
                    toggleTheme: MzTableToggleThemeData(
                      guideColor: Color(0xff00ff00),
                    ),
                  ),
                  child: MzTable.builder(
                    rowCount: nodes.length,
                    rowKey: (i) => nodes[i].$1,
                    treeAt: (i) => i == 0
                        ? nodes[i].$2.copyWith(connectsToNext: true)
                        : nodes[i].$2,
                    tree: MzTableTree(
                      onExpansionChanged: (e) => expanded.add(e.key),
                      guides: MzTreeGuides.solid(
                        indent: 24,
                        // The app's own color, not toggleTheme.guideColor.
                        color: const Color(0x33000000),
                        onGuideTap: (index, level) =>
                            guideTaps.add((index, level)),
                      ),
                    ),
                    columns: [
                      MzColumn(
                        id: 'name',
                        width: const MzColumnWidth.fixed(260),
                        text: (i) => nodes[i].$1,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      // Disclosure lead uses guides.indent (24) rather than default 16.
      final row1 = renderRow(tester, dataRow(1));
      expect(row1.disclosure!.lead, 24);
      expect(row1.resolvedTreeIndent, 24);
      expect(row1.treeGuides!.color, const Color(0x33000000));

      // Tapping the disclosure chevron at x = pad(8) + lead(24) + 6 = 38
      // on row 1 (y = 40 + 40 + 20 = 100) toggles expansion, NOT onGuideTap.
      await tester.tapAt(const Offset(38, 100));
      await tester.pump();
      expect(expanded, ['branch']);
      expect(guideTaps, isEmpty);

      // Tapping ancestor rail 0 at x = pad(8) + 8 = 16 fires onGuideTap.
      await tester.tapAt(const Offset(16, 100));
      await tester.pump();
      expect(guideTaps, [(1, 0)]);

      // Depth-0 thread guide with connectsToNext (expanded parent) is
      // hittable when tapping below/on its rail when onToggle is absent.
      guideTaps.clear();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 240,
                child: MzTableTheme(
                  data: const MzTableThemeData(
                    headerTheme: MzTableRowThemeData(height: 40),
                    dataRowHeight: 40,
                  ),
                  child: MzTable.builder(
                    rowCount: nodes.length,
                    rowKey: (i) => nodes[i].$1,
                    treeAt: (i) => i == 0
                        ? nodes[i].$2.copyWith(connectsToNext: true)
                        : nodes[i].$2,
                    tree: MzTableTree(
                      guides: MzTreeGuides.thread(
                        indent: 24,
                        anchorX: 16,
                        onGuideTap: (index, level) =>
                            guideTaps.add((index, level)),
                      ),
                    ),
                    columns: [
                      MzColumn(
                        id: 'name',
                        width: const MzColumnWidth.fixed(260),
                        text: (i) => nodes[i].$1,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      // Row 0 is depth 0 with expanded: true -> connectsToNext == true;
      // thread line is at x = pad(8) + anchorX(16) = 24, y = 40 + 20 = 60.
      await tester.tapAt(const Offset(24, 60));
      await tester.pump();
      expect(guideTaps, [(0, 0)]);
    });

    testWidgets(
      'offscreen sliver pauses repeating guide glow and resumes when visible',
      (tester) async {
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final nodes = [
          (
            'root',
            const MzTreeNode(depth: 0, hasChildren: true, expanded: true),
          ),
          (
            'child',
            const MzTreeNode(
              depth: 1,
              hasChildren: false,
              expanded: false,
              isLastSibling: true,
              ancestorLines: [false],
            ),
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 200,
                child: CustomScrollView(
                  controller: scrollController,
                  slivers: [
                    const SliverToBoxAdapter(child: SizedBox(height: 600)),
                    MzSliverTable(
                      delegate: MzTableBuilderDelegate(
                        rowCount: nodes.length,
                        rowKey: (i) => nodes[i].$1,
                        treeAt: (i) => nodes[i].$2,
                      ),
                      tree: MzTableTree(
                        guides: MzTreeGuides.solid(
                          highlight: MzTreeGuideHighlight(
                            glowColor: const Color(0xff38bdf8),
                            duration: const Duration(milliseconds: 300),
                            repeat: true,
                            alwaysGlowWhen: (i, info) => info.depth == 1,
                          ),
                        ),
                      ),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(240),
                          text: (i) => nodes[i].$1,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        // Table is completely below the 200px viewport -> glow ticker stopped,
        // so pumpAndSettle completes immediately instead of timing out!
        await tester.pumpAndSettle();

        // Scroll table into view -> repeating glow resumes.
        scrollController.jumpTo(580);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        final row1 = renderRow(tester, dataRow(1));
        expect(row1.treeGuideGlow, isNotNull);
        expect(row1.treeGuideGlow!.value, greaterThan(0.0));

        // Scroll back offscreen -> glow pauses cleanly again.
        scrollController.jumpTo(0);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'resting gradient shader stays cached across vertical scroll when '
      'total > viewport band and adjacent rows get distinct gradient offsets',
      (tester) async {
        final vScroll = ScrollController();
        addTearDown(vScroll.dispose);
        // 30 rows × 40px = 1200px > 200px viewport band.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 200,
                child: MzTableTheme(
                  data: const MzTableThemeData(
                    headerTheme: MzTableRowThemeData(height: 40),
                    dataRowHeight: 40,
                  ),
                  child: MzTable.builder(
                    rowCount: 30,
                    rowKey: (i) => i,
                    verticalDetails: ScrollableDetails.vertical(
                      controller: vScroll,
                    ),
                    treeAt: (i) => i == 0
                        ? const MzTreeNode(
                            depth: 0,
                            hasChildren: true,
                            expanded: true,
                          )
                        : const MzTreeNode(
                            depth: 1,
                            hasChildren: false,
                            expanded: false,
                            ancestorLines: [true],
                          ),
                    tree: const MzTableTree(
                      guides: MzTreeGuides.solid(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xff06b6d4), Color(0xffec4899)],
                        ),
                      ),
                    ),
                    columns: [
                      MzColumn(
                        id: 'name',
                        width: const MzColumnWidth.fixed(240),
                        text: (i) => 'row $i',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        final row1 = renderRow(tester, dataRow(1));
        final row2 = renderRow(tester, dataRow(2));
        final shaderBefore = row1.debugCachedRestingGuideShader;
        final rect1 = row1.debugCachedRestingGuideRect;
        final rect2 = row2.debugCachedRestingGuideRect;

        expect(shaderBefore, isNotNull);
        expect(rect1, isNotNull);
        expect(rect2, isNotNull);
        // Adjacent rows receive distinct continuous offsets (40px apart).
        expect((rect1!.top - rect2!.top).abs(), closeTo(40.0, 0.5));

        // Scroll vertically while row 1 stays onscreen -> shader stays cached.
        vScroll.jumpTo(20);
        await tester.pump();
        expect(
          identical(row1.debugCachedRestingGuideShader, shaderBefore),
          isTrue,
        );
        expect(row1.debugCachedRestingGuideRect, rect1);
      },
    );

    testWidgets(
      'scrolling past initial 256-row scan to alwaysGlowWhen row starts glow '
      'without triggering markNeedsPaint during paint',
      (tester) async {
        final vScroll = ScrollController();
        addTearDown(vScroll.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 200,
                child: MzTableTheme(
                  data: const MzTableThemeData(
                    headerTheme: MzTableRowThemeData(height: 40),
                    dataRowHeight: 40,
                  ),
                  child: MzTable.builder(
                    rowCount: 300,
                    rowKey: (i) => i,
                    verticalDetails: ScrollableDetails.vertical(
                      controller: vScroll,
                    ),
                    treeAt: (i) => i == 0
                        ? const MzTreeNode(
                            depth: 0,
                            hasChildren: true,
                            expanded: true,
                          )
                        : const MzTreeNode(
                            depth: 1,
                            hasChildren: false,
                            expanded: false,
                            ancestorLines: [true],
                          ),
                    tree: MzTableTree(
                      guides: MzTreeGuides.solid(
                        activeIndex: 268,
                        highlight: MzTreeGuideHighlight(
                          glowColor: const Color(0xff38bdf8),
                          duration: const Duration(milliseconds: 200),
                          alwaysGlowWhen: (i, info) => i == 270,
                        ),
                      ),
                    ),
                    columns: [
                      MzColumn(
                        id: 'name',
                        width: const MzColumnWidth.fixed(240),
                        text: (i) => 'row $i',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        // Let the initial one-shot active sweep finish so _guideGlow stops.
        await tester.pumpAndSettle();

        // Jump so both active row 268 (inGlowingBranch == true) and row 270
        // (alwaysGlowWhen == true, beyond the 256-row initial scan) paint in
        // the same frame. Must not assert !debugDoingPaint.
        vScroll.jumpTo(268 * 40.0);
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(milliseconds: 80));
        expect(tester.takeException(), isNull);
        final row270 = renderRow(tester, dataRow(270));
        expect(row270.treeGuideGlow, isNotNull);
        expect(row270.treeGuideGlow!.value, greaterThan(0.0));
      },
    );

    testWidgets(
      'disabling tree guide highlight stops and keeps _guideGlow alive until '
      'dispose so captured/reparented rows never hit use-after-dispose',
      (tester) async {
        final tableKey = GlobalKey();
        MzTreeGuideHighlight? hl = const MzTreeGuideHighlight(
          glowColor: Color(0xff38bdf8),
          duration: Duration(milliseconds: 300),
          repeat: true,
        );
        var wrapped = false;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  final table = SizedBox(
                    key: tableKey,
                    width: 300,
                    height: 200,
                    child: MzTable.builder(
                      rowCount: 4,
                      rowKey: (i) => i,
                      itemExtent: 40,
                      treeAt: (i) => i == 0
                          ? const MzTreeNode(
                              depth: 0,
                              hasChildren: true,
                              expanded: true,
                            )
                          : const MzTreeNode(
                              depth: 1,
                              hasChildren: false,
                              expanded: false,
                              ancestorLines: [true],
                            ),
                      tree: MzTableTree(
                        guides: MzTreeGuides.solid(
                          activeIndex: 1,
                          highlight: hl,
                        ),
                      ),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(240),
                          text: (i) => 'row $i',
                        ),
                      ],
                    ),
                  );
                  return wrapped
                      ? ColoredBox(color: const Color(0x00000000), child: table)
                      : table;
                },
              ),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 50));
        final row1 = renderRow(tester, dataRow(1));
        final capturedGlow = row1.treeGuideGlow!;
        expect(capturedGlow, isNotNull);

        // Disable highlight AND reparent in the same frame -> must not throw
        // use-after-dispose when rows detach/reattach or update listeners.
        void noop() {}
        rebuild(() {
          hl = null;
          wrapped = true;
        });
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(renderRow(tester, dataRow(1)).treeGuideGlow, isNull);
        // Old captured AnimationController stays alive (stopped) until table
        // State.dispose(), so late listener add/remove never throws.
        capturedGlow
          ..addListener(noop)
          ..removeListener(noop);
        expect(capturedGlow.value, 0.0);

        // Zero duration also keeps controller alive and stopped.
        rebuild(
          () => hl = const MzTreeGuideHighlight(
            glowColor: Color(0xff38bdf8),
            duration: Duration.zero,
          ),
        );
        await tester.pump();
        expect(renderRow(tester, dataRow(1)).treeGuideGlow, isNull);

        // Re-enabling highlight reuses the controller and animates again.
        rebuild(
          () => hl = const MzTreeGuideHighlight(
            glowColor: Color(0xff38bdf8),
            duration: Duration(milliseconds: 300),
            repeat: true,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(
          renderRow(tester, dataRow(1)).treeGuideGlow,
          same(capturedGlow),
        );
        expect(capturedGlow.value, greaterThan(0.0));

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'table tree guides hoist branch-bit start once per window and cache '
      'static branch shaders across repaints, clearing cleanly on detach',
      (tester) async {
        const activeGrad = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff2563eb), Color(0xff38bdf8)],
        );
        const restGrad = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff94a3b8), Color(0xff64748b)],
        );
        int? activeIndex = 5;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return SizedBox(
                    width: 300,
                    height: 600,
                    child: MzTable.builder(
                      rowCount: 20,
                      rowKey: (i) => i,
                      itemExtentBuilder: (i) => i.isEven ? 36.0 : 44.0,
                      treeAt: (i) => i == 0
                          ? const MzTreeNode(
                              depth: 0,
                              hasChildren: true,
                              expanded: true,
                            )
                          : MzTreeNode(
                              depth: 1,
                              hasChildren: false,
                              expanded: false,
                              isLastSibling: i == 19,
                              ancestorLines: const [true],
                            ),
                      tree: MzTableTree(
                        guides: MzTreeGuides.solid(
                          gradient: restGrad,
                          activeIndex: activeIndex,
                          activeGradient: activeGrad,
                        ),
                      ),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(240),
                          text: (i) => 'row $i',
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );

        final row1 = renderRow(tester, dataRow(1));
        final guideCache = row1.textCache.treeGuides!;
        // All ~15 visible rows shared a single MzTreeGuideRowPainter.start().
        expect(guideCache.debugStartCount, 1);

        final branchShader1 = row1.debugCachedBranchGuideShader;
        final restShader1 = row1.debugCachedRestingGuideShader;
        expect(branchShader1, isNotNull);
        expect(restShader1, isNotNull);
        expect(branchShader1!.debugDisposed, isFalse);

        // Repainting visible rows reuses both cached shaders and performs 0
        // extra start() / computeBranchBits() calls.
        row1.markNeedsPaint();
        renderRow(tester, dataRow(2)).markNeedsPaint();
        await tester.pump();
        expect(guideCache.debugStartCount, 1);
        expect(
          identical(row1.debugCachedBranchGuideShader, branchShader1),
          isTrue,
        );
        expect(
          identical(row1.debugCachedRestingGuideShader, restShader1),
          isTrue,
        );

        // Clearing activeIndex disposes the cached branch shader on the row.
        rebuild(() => activeIndex = null);
        await tester.pump();
        expect(row1.debugCachedBranchGuideShader, isNull);
        expect(branchShader1.debugDisposed, isTrue);

        // Unmounting disposes the resting shader and clears the table cache.
        await tester.pumpWidget(const SizedBox.shrink());
        expect(restShader1!.debugDisposed, isTrue);
      },
    );

    testWidgets(
      'MzTableGuideCache never retains or invokes a disposed RenderMzTableRow '
      'when scrolling past row 0 inside the cached window',
      (tester) async {
        final vScroll = ScrollController();
        addTearDown(vScroll.dispose);
        final paintedByRow = <int, (MzTreeItemInfo?, MzTreeItemInfo?)>{};

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 200,
                child: MzTable.builder(
                  rowCount: 100,
                  rowKey: (i) => i,
                  itemExtent: 40,
                  verticalDetails: ScrollableDetails.vertical(
                    controller: vScroll,
                  ),
                  treeAt: (i) => MzTreeNode(
                    depth: i == 0 ? 0 : (i.isEven ? 1 : 2),
                    hasChildren: i == 0,
                    expanded: i == 0,
                    connectsToNext: i < 99,
                    ancestorLines: i == 0 ? const [] : const [true],
                  ),
                  tree: MzTableTree(
                    guides: MzTreeGuides.custom(
                      style: MzTreeGuideStyle.thread,
                      painter: (canvas, rect, details) {
                        paintedByRow[details.index] = (
                          details.previousInfo,
                          details.nextInfo,
                        );
                      },
                    ),
                  ),
                  columns: [
                    MzColumn(
                      id: 'name',
                      width: const MzColumnWidth.fixed(240),
                      text: (i) => 'row $i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final row0 = renderRow(tester, dataRow(0));
        final guideCache = row0.textCache.treeGuides!;
        expect(guideCache.debugStartCount, 1);

        // Scroll to row 25 (1000px): row 0 unmounts & disposes while row 25
        // stays inside the initial [0..80] cached guide window.
        vScroll.jumpTo(1000);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(row0.debugDisposed, isTrue);
        // Row 25 hit the cached window and still read accurate previous/next
        // tree info via the table delegate without touching disposed row 0.
        expect(guideCache.debugStartCount, 1);
        final (prev25, next25) = paintedByRow[25]!;
        expect(prev25?.depth, 1); // row 24 is even -> depth 1
        expect(next25?.depth, 1); // row 26 is even -> depth 1
      },
    );

    testWidgets(
      'didUpdateWidget unconditionally invalidates MzTableGuideCache when '
      'reusing the same delegate and tear-off itemExtentBuilder across '
      'setState',
      (tester) async {
        final delegate = _MutableTreeDelegate([
          const MzTreeNode(depth: 0, hasChildren: true, expanded: true),
          const MzTreeNode(
            depth: 1,
            hasChildren: false,
            expanded: false,
            ancestorLines: [true],
          ),
          const MzTreeNode(
            depth: 1,
            hasChildren: false,
            expanded: false,
            ancestorLines: [true],
          ),
          const MzTreeNode(
            depth: 1,
            hasChildren: false,
            expanded: false,
            ancestorLines: [true],
          ),
          const MzTreeNode(
            depth: 1,
            hasChildren: false,
            expanded: false,
            isLastSibling: true,
            ancestorLines: [true],
          ),
        ]);
        final extents = _MutableExtents([40, 40, 40, 40, 40]);
        final branchRects = <int, Rect?>{};
        final activeBranchFlags = <int, bool>{};
        final tree = MzTableTree(
          guides: MzTreeGuides.custom(
            activeIndex: 0,
            highlight: const MzTreeGuideHighlight(
              duration: Duration(milliseconds: 200),
            ),
            painter: (canvas, rect, details) {
              branchRects[details.index] = details.branchRect;
              activeBranchFlags[details.index] = details.isBranchActive;
            },
          ),
        );
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return SizedBox(
                    width: 300,
                    height: 400,
                    child: MzTable(
                      delegate: delegate,
                      itemExtentBuilder: extents.extentOf,
                      tree: tree,
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(240),
                          text: (i) => 'row $i',
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );

        final row1 = renderRow(tester, dataRow(1));
        final guideCache = row1.textCache.treeGuides!;
        expect(guideCache.debugStartCount, 1);
        expect(activeBranchFlags[3], isTrue);
        // Active branch spans rows 0..4 (5 × 40 = 200px).
        expect(branchRects[2]!.height, closeTo(200.0, 0.5));

        // Mutate tree topology & extents in place while reusing the exact
        // same delegate, tree, and tear-off itemExtentBuilder.
        delegate.nodes[2] = const MzTreeNode(
          depth: 1,
          hasChildren: false,
          expanded: false,
          isLastSibling: true,
          ancestorLines: [true],
        );
        delegate.nodes[3] = const MzTreeNode(
          depth: 0,
          hasChildren: false,
          expanded: false,
        );
        delegate.nodes[4] = const MzTreeNode(
          depth: 0,
          hasChildren: false,
          expanded: false,
        );
        extents.values[1] = 80;

        branchRects.clear();
        activeBranchFlags.clear();
        rebuild(() {});
        await tester.pump();

        expect(guideCache.debugStartCount, greaterThan(1));
        // Row 3 is now depth 0 (outside the active branch), and active branch
        // rows 0..2 now sum to 40 + 80 + 40 = 160px.
        expect(activeBranchFlags[3], isNot(isTrue));
        expect(branchRects[2]!.height, closeTo(160.0, 0.5));
      },
    );

    testWidgets(
      'clearing treeGuides releases cached resting and branch shaders in '
      '_updateScope while rows remain mounted',
      (tester) async {
        const activeGrad = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff2563eb), Color(0xff38bdf8)],
        );
        const restGrad = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff94a3b8), Color(0xff64748b)],
        );
        var showGuides = true;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return SizedBox(
                    width: 300,
                    height: 300,
                    child: MzTable.builder(
                      rowCount: 4,
                      rowKey: (i) => i,
                      itemExtent: 40,
                      treeAt: (i) => i == 0
                          ? const MzTreeNode(
                              depth: 0,
                              hasChildren: true,
                              expanded: true,
                            )
                          : const MzTreeNode(
                              depth: 1,
                              hasChildren: false,
                              expanded: false,
                              ancestorLines: [true],
                            ),
                      tree: showGuides
                          ? const MzTableTree(
                              guides: MzTreeGuides.solid(
                                gradient: restGrad,
                                activeIndex: 1,
                                activeGradient: activeGrad,
                              ),
                            )
                          : const MzTableTree(),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(240),
                          text: (i) => 'row $i',
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );

        final row1 = renderRow(tester, dataRow(1));
        final restShader = row1.debugCachedRestingGuideShader!;
        final branchShader = row1.debugCachedBranchGuideShader!;
        expect(restShader.debugDisposed, isFalse);
        expect(branchShader.debugDisposed, isFalse);

        // Turn treeGuides null while keeping row1 mounted.
        rebuild(() => showGuides = false);
        await tester.pump();
        expect(row1.debugDisposed, isFalse);
        expect(row1.debugCachedRestingGuideShader, isNull);
        expect(row1.debugCachedBranchGuideShader, isNull);
        expect(restShader.debugDisposed, isTrue);
        expect(branchShader.debugDisposed, isTrue);
      },
    );

    testWidgets(
      'failing Gradient.createShader does not poison cached shader keys on '
      'subsequent paints',
      (tester) async {
        final flakyRest = _FlakyOnceGradient(
          const [Color(0xff94a3b8), Color(0xff64748b)],
        );
        final flakyBranch = _FlakyOnceGradient(
          const [Color(0xff2563eb), Color(0xff38bdf8)],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 200,
                child: MzTable.builder(
                  rowCount: 2,
                  rowKey: (i) => i,
                  itemExtent: 40,
                  treeAt: (i) => i == 0
                      ? const MzTreeNode(
                          depth: 0,
                          hasChildren: true,
                          expanded: true,
                        )
                      : const MzTreeNode(
                          depth: 1,
                          hasChildren: false,
                          expanded: false,
                          isLastSibling: true,
                          ancestorLines: [true],
                        ),
                  tree: MzTableTree(
                    guides: MzTreeGuides.solid(
                      gradient: flakyRest,
                      activeIndex: 1,
                      activeGradient: flakyBranch,
                    ),
                  ),
                  columns: [
                    MzColumn(
                      id: 'name',
                      width: const MzColumnWidth.fixed(240),
                      text: (i) => 'row $i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        // First paint throws on flakyRest.createShader.
        expect(tester.takeException(), isA<StateError>());
        final row1 = renderRow(tester, dataRow(1));
        expect(row1.debugCachedRestingGuideShader, isNull);

        // Second paint succeeds for flakyRest, throws on flakyBranch.
        row1.markNeedsPaint();
        await tester.pump();
        expect(tester.takeException(), isA<StateError>());
        expect(row1.debugCachedRestingGuideShader, isNotNull);
        expect(row1.debugCachedBranchGuideShader, isNull);

        // Third paint retries flakyBranch (not poisoned) and succeeds.
        row1.markNeedsPaint();
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(row1.debugCachedRestingGuideShader, isNotNull);
        expect(row1.debugCachedBranchGuideShader, isNotNull);
      },
    );

    testWidgets(
      'MediaQuery disableAnimations pauses repeating tree guide glow and '
      'resumes when animations are re-enabled',
      (tester) async {
        var disableAnimations = true;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(disableAnimations: disableAnimations),
                    child: SizedBox(
                      width: 300,
                      height: 200,
                      child: MzTable.builder(
                        rowCount: 3,
                        rowKey: (i) => i,
                        itemExtent: 40,
                        treeAt: (i) => i == 0
                            ? const MzTreeNode(
                                depth: 0,
                                hasChildren: true,
                                expanded: true,
                              )
                            : const MzTreeNode(
                                depth: 1,
                                hasChildren: false,
                                expanded: false,
                                ancestorLines: [true],
                              ),
                        tree: const MzTableTree(
                          guides: MzTreeGuides.solid(
                            activeIndex: 1,
                            highlight: MzTreeGuideHighlight(
                              glowColor: Color(0xff38bdf8),
                              duration: Duration(milliseconds: 300),
                              repeat: true,
                            ),
                          ),
                        ),
                        columns: [
                          MzColumn(
                            id: 'name',
                            width: const MzColumnWidth.fixed(240),
                            text: (i) => 'row $i',
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );

        // With disableAnimations: true, repeating glow stays stopped so
        // pumpAndSettle completes immediately with 0 pending frames.
        await tester.pumpAndSettle();
        final row1 = renderRow(tester, dataRow(1));
        expect(row1.treeGuideGlow, isNotNull);
        expect(row1.treeGuideGlow!.value, 0.0);

        // Re-enabling animations resumes the repeating glow.
        rebuild(() => disableAnimations = false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(row1.treeGuideGlow!.value, greaterThan(0.0));

        // Disabling animations again stops the repeating ticker.
        rebuild(() => disableAnimations = true);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'MzTreeGlowEffect.trace renders full active highlight under '
      'disableAnimations: true and settles to 1.0 when toggled mid-sweep',
      (tester) async {
        const restColor = Color(0xff94a3b8);
        const activeColor = Color(0xff2563eb);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(disableAnimations: true),
                  child: SizedBox(
                    width: 300,
                    height: 200,
                    child: MzTable.builder(
                      rowCount: 3,
                      rowKey: (i) => i,
                      itemExtent: 40,
                      treeAt: (i) => i == 0
                          ? const MzTreeNode(
                              depth: 0,
                              hasChildren: true,
                              expanded: true,
                            )
                          : const MzTreeNode(
                              depth: 1,
                              hasChildren: false,
                              expanded: false,
                              ancestorLines: [true],
                            ),
                      tree: const MzTableTree(
                        guides: MzTreeGuides.solid(
                          color: restColor,
                          activeColor: activeColor,
                          activeIndex: 1,
                          highlight: MzTreeGuideHighlight(
                            effect: MzTreeGlowEffect.trace,
                            duration: Duration(milliseconds: 400),
                          ),
                        ),
                      ),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(240),
                          text: (i) => 'row $i',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        final row1 = renderRow(tester, dataRow(1));
        expect(row1.treeGuideGlow!.value, 0.0);
        // With disableAnimations: true, trace progress is 1.0 so the active
        // trace highlight still paints over the resting connector instead of
        // disappearing at t == 0.0.
        expect(
          row1,
          paints
            ..line(color: restColor)
            ..line(color: activeColor)
            ..line(color: restColor)
            ..line(color: activeColor),
        );

        // Now verify custom painter sees progress == 1.0 initially AND after
        // toggling disableAnimations false -> true mid-sweep (not frozen).
        final progressSeen = <double>[];
        var customDisable = true;
        late StateSetter rebuildCustom;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuildCustom = setState;
                  return MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(disableAnimations: customDisable),
                    child: SizedBox(
                      width: 300,
                      height: 200,
                      child: MzTable.builder(
                        rowCount: 3,
                        rowKey: (i) => i,
                        itemExtent: 40,
                        treeAt: (i) => i == 0
                            ? const MzTreeNode(
                                depth: 0,
                                hasChildren: true,
                                expanded: true,
                              )
                            : const MzTreeNode(
                                depth: 1,
                                hasChildren: false,
                                expanded: false,
                                ancestorLines: [true],
                              ),
                        tree: MzTableTree(
                          guides: MzTreeGuides.custom(
                            color: restColor,
                            activeColor: activeColor,
                            activeIndex: 1,
                            highlight: const MzTreeGuideHighlight(
                              effect: MzTreeGlowEffect.trace,
                              duration: Duration(milliseconds: 400),
                            ),
                            painter: (canvas, gutterRect, details) {
                              if (details.index == 1) {
                                progressSeen.add(details.glowProgress);
                              }
                              details.guides.paintDefault(
                                canvas,
                                gutterRect,
                                details,
                              );
                            },
                          ),
                        ),
                        columns: [
                          MzColumn(
                            id: 'name',
                            width: const MzColumnWidth.fixed(240),
                            text: (i) => 'row $i',
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        expect(progressSeen.last, 1.0);

        // Re-enable animations and advance mid-sweep.
        rebuildCustom(() => customDisable = false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 160));
        expect(progressSeen.last, greaterThan(0.0));
        expect(progressSeen.last, lessThan(1.0));

        // Toggle disableAnimations back to true mid-sweep -> settles to 1.0.
        rebuildCustom(() => customDisable = true);
        await tester.pumpAndSettle();
        expect(progressSeen.last, 1.0);
      },
    );

    testWidgets(
      'hovered-only branch with traceOnHover: false skips highlight gradient '
      'and glow shader allocation',
      (tester) async {
        const hoverColor = Color(0xfff59e0b);
        const hlGrad = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff2563eb), Color(0xff38bdf8)],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 300,
                  height: 200,
                  child: MzTableTheme(
                    data: const MzTableThemeData(
                      headerTheme: MzTableRowThemeData(height: 40),
                      dataRowHeight: 40,
                    ),
                    child: MzTable.builder(
                      rowCount: 2,
                      rowKey: (i) => i,
                      treeAt: (i) => i == 0
                          ? const MzTreeNode(
                              depth: 0,
                              hasChildren: true,
                              expanded: true,
                            )
                          : const MzTreeNode(
                              depth: 1,
                              hasChildren: false,
                              expanded: false,
                              isLastSibling: true,
                              ancestorLines: [true],
                            ),
                      tree: const MzTableTree(
                        guides: MzTreeGuides.rail(
                          indent: 20,
                          color: Color(0xff94a3b8),
                          hoverColor: hoverColor,
                          highlight: MzTreeGuideHighlight(
                            traceOnHover: false,
                            gradient: hlGrad,
                            glowColor: Color(0xff38bdf8),
                            blurRadius: 4,
                            duration: Duration(milliseconds: 400),
                          ),
                        ),
                      ),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(240),
                          text: (i) => 'row $i',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        // Hover rail 0 of row 1 (y = 40 header + 40 row0 + 20 mid row1 = 100).
        await mouse.moveTo(const Offset(18, 100));
        await tester.pump();

        final row1 = renderRow(tester, dataRow(1));
        expect(row1.debugCachedBranchGuideShader, isNull);
        expect(row1, paints..line(color: hoverColor));
      },
    );

    testWidgets(
      'static activeGradient builds shader over full multi-row activeSpan '
      'height with highlight: null and traceOnActive: false, even when '
      'another branch is hovered',
      (tester) async {
        // Branch 1 (rows 0..5 = 6 rows * 40px = 240px), with nested sub-branch
        // rows 1..3 (3 rows * 40px = 120px) so hovering rail 1 of row 2
        // overlaps active branch (0..5) on row 2.
        // Branch 2 (rows 6..9 = 4 rows * 40px = 160px) is disjoint.
        const nodes = [
          MzTreeNode(depth: 0, hasChildren: true, expanded: true), // 0
          MzTreeNode(
            depth: 1,
            hasChildren: true,
            expanded: true,
            ancestorLines: [true],
          ), // 1
          MzTreeNode(
            depth: 2,
            hasChildren: false,
            expanded: false,
            ancestorLines: [true, true],
          ), // 2
          MzTreeNode(
            depth: 2,
            hasChildren: false,
            expanded: false,
            isLastSibling: true,
            ancestorLines: [true, true],
          ), // 3
          MzTreeNode(
            depth: 1,
            hasChildren: false,
            expanded: false,
            ancestorLines: [true],
          ), // 4
          MzTreeNode(
            depth: 1,
            hasChildren: false,
            expanded: false,
            isLastSibling: true,
            ancestorLines: [true],
          ), // 5
          MzTreeNode(depth: 0, hasChildren: true, expanded: true), // 6
          MzTreeNode(
            depth: 1,
            hasChildren: false,
            expanded: false,
            ancestorLines: [true],
          ), // 7
          MzTreeNode(
            depth: 1,
            hasChildren: false,
            expanded: false,
            ancestorLines: [true],
          ), // 8
          MzTreeNode(
            depth: 1,
            hasChildren: false,
            expanded: false,
            isLastSibling: true,
            ancestorLines: [true],
          ), // 9
        ];

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);

        for (final highlight in <MzTreeGuideHighlight?>[
          null,
          const MzTreeGuideHighlight(
            traceOnActive: false,
            duration: Duration(milliseconds: 400),
          ),
        ]) {
          await mouse.moveTo(Offset.zero);
          var activeGrad = _RecordingGradient(const [
            Color(0xff2563eb),
            Color(0xff38bdf8),
          ]);
          late StateSetter rebuild;

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 300,
                    height: 500,
                    child: StatefulBuilder(
                      builder: (context, setState) {
                        rebuild = setState;
                        return MzTableTheme(
                          data: const MzTableThemeData(
                            headerTheme: MzTableRowThemeData(height: 40),
                            dataRowHeight: 40,
                          ),
                          child: MzTable.builder(
                            rowCount: nodes.length,
                            rowKey: (i) => i,
                            itemExtent: 40,
                            treeAt: (i) => nodes[i],
                            tree: MzTableTree(
                              guides: MzTreeGuides.solid(
                                indent: 20,
                                activeIndex: 5,
                                activeGradient: activeGrad,
                                highlight: highlight,
                              ),
                            ),
                            columns: [
                              MzColumn(
                                id: 'name',
                                width: const MzColumnWidth.fixed(260),
                                text: (i) => 'row $i',
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          );

          // Initial paint: rows 1..5 all paint activeGradient over the full
          // 6-row activeSpan (240px), never a single-row 40px rect.
          expect(activeGrad.rects, hasLength(5));
          for (final r in activeGrad.rects) {
            expect(
              r.height,
              240.0,
              reason: 'highlight=$highlight initial activeGradient rect=$r',
            );
          }
          final initialRow2Shader = renderRow(
            tester,
            dataRow(2),
          ).debugCachedBranchGuideShader;
          expect(initialRow2Shader, isNotNull);

          // Hover disjoint branch 2 (row 7, y = 40 header + 7*40 + 20 = 340).
          await mouse.moveTo(const Offset(18, 340));
          await tester.pump();
          expect(
            renderRow(tester, dataRow(2)).debugCachedBranchGuideShader,
            same(initialRow2Shader),
          );
          final disjointGrad = _RecordingGradient(const [
            Color(0xff1d4ed8),
            Color(0xff0ea5e9),
          ]);
          rebuild(() => activeGrad = disjointGrad);
          await tester.pump();
          expect(disjointGrad.rects, hasLength(5));
          for (final r in disjointGrad.rects) {
            expect(
              r.height,
              240.0,
              reason:
                  'highlight=$highlight activeGradient rect while hovering '
                  'disjoint branch: $r',
            );
          }

          // Hover overlapping sub-branch rail 1 on row 2
          // (y = 40 header + 2*40 + 20 = 140, rail 1 x ~= 38).
          await mouse.moveTo(const Offset(38, 140));
          await tester.pump();
          final overlapGrad = _RecordingGradient(const [
            Color(0xff1e40af),
            Color(0xff0284c7),
          ]);
          rebuild(() => activeGrad = overlapGrad);
          await tester.pump();
          expect(overlapGrad.rects, hasLength(5));
          for (final r in overlapGrad.rects) {
            expect(
              r.height,
              240.0,
              reason:
                  'highlight=$highlight activeGradient rect while hovering '
                  'overlapping branch: $r',
            );
          }

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        }
      },
    );

    testWidgets(
      'overlapping active (traceOnActive: false) and hovered '
      '(traceOnHover: true) branches keep non-null glowShader on shared rows',
      (tester) async {
        // Active branch: rows 0..5 (depth 0 -> depth 1..2).
        // Hovered sub-branch: rows 1..3 (rail 1 on row 2).
        // Row 2 carries both active rail 0 and hovered rail 1.
        const nodes = [
          MzTreeNode(depth: 0, hasChildren: true, expanded: true), // 0
          MzTreeNode(
            depth: 1,
            hasChildren: true,
            expanded: true,
            ancestorLines: [true],
          ), // 1
          MzTreeNode(
            depth: 2,
            hasChildren: false,
            expanded: false,
            ancestorLines: [true, true],
          ), // 2
          MzTreeNode(
            depth: 2,
            hasChildren: false,
            expanded: false,
            isLastSibling: true,
            ancestorLines: [true, true],
          ), // 3
          MzTreeNode(
            depth: 1,
            hasChildren: false,
            expanded: false,
            isLastSibling: true,
            ancestorLines: [true],
          ), // 4
        ];
        final glowGrad = _RecordingNonLinearGradient(const [
          Color(0xfff59e0b),
          Color(0xfffef08a),
        ]);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 300,
                  height: 300,
                  child: MzTableTheme(
                    data: const MzTableThemeData(
                      headerTheme: MzTableRowThemeData(height: 40),
                      dataRowHeight: 40,
                    ),
                    child: MzTable.builder(
                      rowCount: nodes.length,
                      rowKey: (i) => i,
                      itemExtent: 40,
                      treeAt: (i) => nodes[i],
                      tree: MzTableTree(
                        guides: MzTreeGuides.solid(
                          indent: 20,
                          activeIndex: 4,
                          activeColor: const Color(0xff2563eb),
                          hoverColor: const Color(0xfff59e0b),
                          highlight: MzTreeGuideHighlight(
                            traceOnActive: false,
                            glowGradient: glowGrad,
                            duration: const Duration(milliseconds: 400),
                          ),
                        ),
                      ),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(260),
                          text: (i) => 'row $i',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        // Hover rail 1 on row 2
        // (y = 40 header + 2*40 + 20 = 140, rail 1 x ~= 38).
        await mouse.moveTo(const Offset(38, 140));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        final row2 = renderRow(tester, dataRow(2));
        final recorded = <Paint>[];
        final layer = ContainerLayer();
        addTearDown(layer.dispose);
        glowGrad.rects.clear();
        row2.paint(
          _RecordingPaintingContext(
            layer,
            _RecordingCanvas(recorded),
            Offset.zero & row2.size,
          ),
          Offset.zero,
        );

        expect(
          glowGrad.rects,
          isNotEmpty,
          reason:
              'shared row must build glowShader for hovered traceOnHover '
              'branch even when overlapping active traceOnActive: false branch',
        );
        expect(glowGrad.rects.single.height, 120.0);
        expect(
          recorded.any((p) => p.shader != null),
          isTrue,
          reason: 'shared row must paint with non-null glowShader',
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'alwaysGlowWhen does not strip activeColor or halo non-matching active '
      'row in MzTable',
      (tester) async {
        const restGray = Color(0xff94a3b8);
        const activeBlue = Color(0xff2563eb);
        const glowRed = Color(0xffef4444);
        final nodes = [
          (
            'root',
            const MzTreeNode(depth: 0, hasChildren: true, expanded: true),
          ),
          (
            'r1',
            const MzTreeNode(depth: 1, hasChildren: false, expanded: false),
          ),
          (
            'r2',
            const MzTreeNode(depth: 1, hasChildren: false, expanded: false),
          ),
          (
            'r3',
            const MzTreeNode(
              depth: 1,
              hasChildren: false,
              expanded: false,
              isLastSibling: true,
              ancestorLines: [false],
            ),
          ),
        ];

        Widget build({required double height, required MzTreeGuides guides}) =>
            MaterialApp(
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 300,
                    height: height,
                    child: MzTableTheme(
                      data: const MzTableThemeData(
                        headerTheme: MzTableRowThemeData(height: 40),
                        dataRowHeight: 40,
                      ),
                      child: MzTable.builder(
                        rowCount: nodes.length,
                        rowKey: (i) => nodes[i].$1,
                        treeAt: (i) => nodes[i].$2,
                        tree: MzTableTree(guides: guides),
                        columns: [
                          MzColumn(
                            id: 'name',
                            width: const MzColumnWidth.fixed(240),
                            text: (i) => nodes[i].$1,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );

        List<Paint> linePaintsOf(RenderMzTableRow row) {
          final seen = <Paint>[];
          final layer = ContainerLayer();
          addTearDown(layer.dispose);
          row.paint(
            _RecordingPaintingContext(
              layer,
              _RecordingCanvas(seen),
              Offset.zero & row.size,
            ),
            Offset.zero,
          );
          return seen;
        }

        final traceGuides = MzTreeGuides.solid(
          color: restGray,
          activeColor: activeBlue,
          activeIndex: 1,
          highlight: MzTreeGuideHighlight(
            traceOnActive: false,
            traceOnHover: false,
            effect: MzTreeGlowEffect.trace,
            glowColor: glowRed,
            duration: const Duration(milliseconds: 400),
            repeat: true,
            alwaysGlowWhen: (i, _) => i == 3,
          ),
        );

        // 1. Row 3 offscreen (height 140 = 40 header + 2.5 rows): active row 1
        // keeps activeBlue (NOT resting restGray) and is not glowing.
        await tester.pumpWidget(build(height: 140, guides: traceGuides));
        final row1Off = renderRow(tester, dataRow(1));
        expect(row1Off.inGlowingBranch, isFalse);
        final offLines = linePaintsOf(row1Off)
            .where((p) => p.strokeWidth > 0)
            .toList();
        expect(
          offLines.any((p) => p.color.toARGB32() == activeBlue.toARGB32()),
          isTrue,
        );
        expect(
          offLines.any((p) => p.color.toARGB32() == restGray.toARGB32()),
          isFalse,
        );

        // 2. Row 3 visible and animating: row 1 still paints activeBlue with
        // no spurious halo/glow strokes while row 3 glows.
        final haloGuides = MzTreeGuides.solid(
          color: restGray,
          activeColor: activeBlue,
          activeIndex: 1,
          highlight: MzTreeGuideHighlight(
            traceOnActive: false,
            traceOnHover: false,
            glowColor: glowRed,
            blurRadius: 4,
            duration: const Duration(milliseconds: 400),
            repeat: true,
            alwaysGlowWhen: (i, _) => i == 3,
          ),
        );
        await tester.pumpWidget(build(height: 240, guides: haloGuides));
        await tester.pump(const Duration(milliseconds: 200));
        final row1On = renderRow(tester, dataRow(1));
        final row3On = renderRow(tester, dataRow(3));
        expect(row1On.inGlowingBranch, isFalse);
        expect(row3On.inGlowingBranch, isTrue);
        final row1Lines = linePaintsOf(row1On);
        expect(
          row1Lines.any((p) => p.color.toARGB32() == activeBlue.toARGB32()),
          isTrue,
        );
        expect(
          row1Lines.any(
            (p) =>
                p.color.toARGB32() == glowRed.toARGB32() ||
                p.maskFilter != null,
          ),
          isFalse,
        );
        final row3Lines = linePaintsOf(row3On);
        expect(
          row3Lines.any(
            (p) =>
                p.color.toARGB32() == glowRed.toARGB32() ||
                p.maskFilter != null,
          ),
          isTrue,
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'hovering an alwaysGlowWhen row keeps row-local branchRect instead of '
      'stretching across the hover span',
      (tester) async {
        const nodes = [
          MzTreeNode(depth: 0, hasChildren: true, expanded: true),
          MzTreeNode(depth: 1, hasChildren: false, expanded: false),
          MzTreeNode(depth: 1, hasChildren: false, expanded: false),
          MzTreeNode(
            depth: 1,
            hasChildren: false,
            expanded: false,
            isLastSibling: true,
            ancestorLines: [false],
          ),
        ];
        final glowGrad = _RecordingNonLinearGradient(const [
          Color(0xfff59e0b),
          Color(0xfffef08a),
        ]);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 300,
                  height: 300,
                  child: MzTableTheme(
                    data: const MzTableThemeData(
                      headerTheme: MzTableRowThemeData(height: 40),
                      dataRowHeight: 40,
                    ),
                    child: MzTable.builder(
                      rowCount: nodes.length,
                      rowKey: (i) => i,
                      itemExtent: 40,
                      treeAt: (i) => nodes[i],
                      tree: MzTableTree(
                        guides: MzTreeGuides.solid(
                          indent: 20,
                          hoverColor: const Color(0xfff59e0b),
                          highlight: MzTreeGuideHighlight(
                            traceOnActive: false,
                            glowGradient: glowGrad,
                            blurRadius: 4,
                            duration: const Duration(milliseconds: 400),
                            repeat: true,
                            alwaysGlowWhen: (i, _) => i == 2,
                          ),
                        ),
                      ),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(260),
                          text: (i) => 'row $i',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        // Hover rail 0 on row 2 (y = 40 header + 2*40 + 20 = 140, x ~= 18).
        await mouse.moveTo(const Offset(18, 140));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        List<Rect> paintGlowRects(RenderMzTableRow row) {
          final seen = <Paint>[];
          final layer = ContainerLayer();
          addTearDown(layer.dispose);
          glowGrad.rects.clear();
          row.paint(
            _RecordingPaintingContext(
              layer,
              _RecordingCanvas(seen),
              Offset.zero & row.size,
            ),
            Offset.zero,
          );
          return List<Rect>.of(glowGrad.rects);
        }

        // Row 1 is in the hovered branch (not alwaysGlowWhen): spans multiple
        // rows (> 40 px).
        final row1Rects = paintGlowRects(renderRow(tester, dataRow(1)));
        expect(row1Rects, isNotEmpty);
        expect(row1Rects.single.height, greaterThan(40.0));

        // Row 2 matches alwaysGlowWhen while hovered: keeps row-local bounds
        // (40 px), never stretched to the hovered branch span.
        final row2Rects = paintGlowRects(renderRow(tester, dataRow(2)));
        expect(row2Rects, isNotEmpty);
        expect(row2Rects.single.height, 40.0);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'unhovered non-tracing active rail does not leak hoverGradient or '
      'highlight.gradient',
      (tester) async {
        const restGray = Color(0xff94a3b8);
        const nodes = [
          // Row 0 has activeIndex == 0 (isInActiveBranch == true) with
          // connectsToNext == true (paintable stem) and activeLevel == null
          // (hasActiveGuide == false): must not leak hoverGradient /
          // highlight.gradient when unhovered.
          MzTreeNode(
            depth: 0,
            hasChildren: true,
            expanded: true,
            connectsToNext: true,
          ),
          MzTreeNode(
            depth: 1,
            hasChildren: false,
            expanded: false,
            isLastSibling: true,
            ancestorLines: [false],
          ),
          MzTreeNode(depth: 0, hasChildren: true, expanded: true),
          MzTreeNode(
            depth: 1,
            hasChildren: false,
            expanded: false,
            isLastSibling: true,
            ancestorLines: [false],
          ),
        ];
        final greenGrad = _RecordingGradient(const [
          Color(0xff16a34a),
          Color(0xff86efac),
        ]);
        final redGrad = _RecordingGradient(const [
          Color(0xffdc2626),
          Color(0xfffca5a5),
        ]);

        Widget build({Gradient? hoverGradient}) => MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 240,
                child: MzTableTheme(
                  data: const MzTableThemeData(
                    headerTheme: MzTableRowThemeData(height: 40),
                    dataRowHeight: 40,
                  ),
                  child: MzTable.builder(
                    rowCount: nodes.length,
                    rowKey: (i) => i,
                    itemExtent: 40,
                    treeAt: (i) => nodes[i],
                    tree: MzTableTree(
                      guides: MzTreeGuides.rail(
                        indent: 20,
                        color: restGray,
                        activeIndex: 0,
                        hoverGradient: hoverGradient,
                        highlight: MzTreeGuideHighlight(
                          traceOnActive: false,
                          gradient: redGrad,
                          duration: const Duration(milliseconds: 400),
                        ),
                      ),
                    ),
                    columns: [
                      MzColumn(
                        id: 'name',
                        width: const MzColumnWidth.fixed(240),
                        text: (i) => 'row $i',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        List<Paint> paintRow(int index) {
          final seen = <Paint>[];
          final layer = ContainerLayer();
          addTearDown(layer.dispose);
          final row = renderRow(tester, dataRow(index));
          row.paint(
            _RecordingPaintingContext(
              layer,
              _RecordingCanvas(seen),
              Offset.zero & row.size,
            ),
            Offset.zero,
          );
          return seen;
        }

        // Case 1: hoverGradient + highlight.gradient configured, no hover.
        greenGrad.rects.clear();
        redGrad.rects.clear();
        await tester.pumpWidget(build(hoverGradient: greenGrad));
        expect(greenGrad.rects, isEmpty);
        expect(redGrad.rects, isEmpty);
        final strokesWithHoverGrad = paintRow(0);
        expect(greenGrad.rects, isEmpty);
        expect(redGrad.rects, isEmpty);
        expect(strokesWithHoverGrad.any((p) => p.shader != null), isFalse);

        // Case 2: only highlight.gradient configured, no hover.
        redGrad.rects.clear();
        await tester.pumpWidget(build());
        expect(redGrad.rects, isEmpty);
        final strokesWithHlGrad = paintRow(0);
        expect(redGrad.rects, isEmpty);
        expect(strokesWithHlGrad.any((p) => p.shader != null), isFalse);

        // Sanity: hovering rail 0 on row 3 (sibling branch) DOES apply
        // hoverGradient.
        greenGrad.rects.clear();
        await tester.pumpWidget(build(hoverGradient: greenGrad));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(const Offset(18, 180));
        await tester.pump();
        expect(greenGrad.rects, isNotEmpty);
        expect(paintRow(3).any((p) => p.shader != null), isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'collapsed depth-0 root rows matching alwaysGlowWhen settle cleanly '
      'without spinning an idle glow ticker',
      (tester) async {
        const collapsedRoots = [
          MzTreeNode(depth: 0, hasChildren: true, expanded: false),
          MzTreeNode(depth: 0, hasChildren: true, expanded: false),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 300,
                  height: 200,
                  child: MzTableTheme(
                    data: const MzTableThemeData(
                      headerTheme: MzTableRowThemeData(height: 40),
                      dataRowHeight: 40,
                    ),
                    child: MzTable.builder(
                      rowCount: collapsedRoots.length,
                      rowKey: (i) => i,
                      itemExtent: 40,
                      treeAt: (i) => collapsedRoots[i],
                      tree: MzTableTree(
                        guides: MzTreeGuides.solid(
                          highlight: MzTreeGuideHighlight(
                            traceOnActive: false,
                            traceOnHover: false,
                            duration: const Duration(milliseconds: 400),
                            repeat: true,
                            alwaysGlowWhen: (i, info) => info.hasChildren,
                          ),
                        ),
                      ),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(240),
                          text: (i) => 'root $i',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        // Zero paintable guide lines -> glow ticker must stay stopped so
        // pumpAndSettle completes immediately instead of timing out.
        await tester.pumpAndSettle();
        expect(renderRow(tester, dataRow(0)).inGlowingBranch, isFalse);
        expect(renderRow(tester, dataRow(1)).inGlowingBranch, isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'quick drag (< 100ms, > kTouchSlop) starting on a guide rail does not '
      'fire onGuideTap or jam subsequent guide taps',
      (tester) async {
        final taps = <(int, int)>[];
        final nodes = <(String, MzTreeNode)>[
          (
            'root',
            const MzTreeNode(depth: 0, hasChildren: true, expanded: true),
          ),
          (
            'branch',
            const MzTreeNode(
              depth: 1,
              hasChildren: true,
              expanded: true,
              ancestorLines: [true],
            ),
          ),
          for (var i = 0; i < 10; i++)
            (
              'leaf$i',
              MzTreeNode(
                depth: 2,
                hasChildren: false,
                expanded: false,
                isLastSibling: i == 9,
                ancestorLines: [true, i < 9],
              ),
            ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 300,
                  height: 200,
                  child: MzTableTheme(
                    data: const MzTableThemeData(
                      headerTheme: MzTableRowThemeData(height: 40),
                      dataRowHeight: 40,
                    ),
                    child: MzTable.builder(
                      rowCount: nodes.length,
                      rowKey: (i) => nodes[i].$1,
                      itemExtent: 40,
                      treeAt: (i) => nodes[i].$2,
                      tree: MzTableTree(
                        guides: MzTreeGuides.rail(
                          indent: 20,
                          onGuideTap: (index, level) =>
                              taps.add((index, level)),
                        ),
                      ),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(240),
                          text: (i) => nodes[i].$1,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        // Pointer down on row 2's ancestor rail 0 and drag past kTouchSlop
        // within < 100ms (kPressTimeout) so TapGestureRecognizer is rejected
        // with _sentTapDown == false (onTapCancel never fires).
        final beforeRect = tester.getRect(dataRow(2));
        final drag = await tester.startGesture(
          Offset(beforeRect.left + 18, beforeRect.center.dy),
        );
        await tester.pump(const Duration(milliseconds: 20));
        await drag.moveBy(const Offset(0, -(kTouchSlop + 20)));
        await tester.pump(const Duration(milliseconds: 20));
        await drag.up();
        await tester.pumpAndSettle();

        expect(taps, isEmpty);

        // Subsequent primary tap on row 2's guide rail must fire onGuideTap.
        final afterRect = tester.getRect(dataRow(2));
        await tester.tapAt(Offset(afterRect.left + 18, afterRect.center.dy));
        await tester.pump();

        expect(taps, [(2, 0)]);
      },
    );

    testWidgets(
      'right-click and middle-click on a guide rail do not fire onGuideTap '
      'or jam subsequent primary left-clicks',
      (tester) async {
        final taps = <(int, int)>[];
        const nodes = [
          ('root', MzTreeNode(depth: 0, hasChildren: true, expanded: true)),
          (
            'branch',
            MzTreeNode(
              depth: 1,
              hasChildren: true,
              expanded: true,
              ancestorLines: [true],
            ),
          ),
          (
            'leaf',
            MzTreeNode(
              depth: 2,
              hasChildren: false,
              expanded: false,
              isLastSibling: true,
              ancestorLines: [true, false],
            ),
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 300,
                  height: 200,
                  child: MzTableTheme(
                    data: const MzTableThemeData(
                      headerTheme: MzTableRowThemeData(height: 40),
                      dataRowHeight: 40,
                    ),
                    child: MzTable.builder(
                      rowCount: nodes.length,
                      rowKey: (i) => nodes[i].$1,
                      itemExtent: 40,
                      treeAt: (i) => nodes[i].$2,
                      tree: MzTableTree(
                        guides: MzTreeGuides.rail(
                          indent: 20,
                          onGuideTap: (index, level) =>
                              taps.add((index, level)),
                        ),
                      ),
                      columns: [
                        MzColumn(
                          id: 'name',
                          width: const MzColumnWidth.fixed(240),
                          text: (i) => nodes[i].$1,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final rowRect = tester.getRect(dataRow(2));
        final railAt = Offset(rowRect.left + 18, rowRect.center.dy);

        // Right-click (kSecondaryButton) on guide rail: ignored, does not jam.
        await tester.tapAt(
          railAt,
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(taps, isEmpty);

        // Subsequent primary left-click fires onGuideTap.
        await tester.tapAt(railAt, kind: PointerDeviceKind.mouse);
        await tester.pump();
        expect(taps, [(2, 0)]);

        // Middle-click (kTertiaryButton) on guide rail: ignored, does not jam.
        await tester.tapAt(
          railAt,
          buttons: kTertiaryButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(taps, [(2, 0)]);

        // Subsequent primary left-click still fires onGuideTap.
        await tester.tapAt(railAt, kind: PointerDeviceKind.mouse);
        await tester.pump();
        expect(taps, [(2, 0), (2, 0)]);
      },
    );
  });
}

class _MutableTreeDelegate extends MzTableDelegate {
  _MutableTreeDelegate(this.nodes);

  final List<MzTreeNode> nodes;

  @override
  int get rowCount => nodes.length;

  @override
  Object? rowKey(int index) => index;

  @override
  MzTreeNode? treeAt(int index) => nodes[index];
}

class _MutableExtents {
  _MutableExtents(this.values);

  final List<double> values;

  double? extentOf(int index) => values[index];
}

class _RecordingGradient extends LinearGradient {
  _RecordingGradient(List<Color> colors)
    : rects = <Rect>[],
      super(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: colors,
      );

  final List<Rect> rects;

  @override
  Shader createShader(Rect rect, {TextDirection? textDirection}) {
    rects.add(rect);
    return super.createShader(rect, textDirection: textDirection);
  }
}

class _RecordingNonLinearGradient extends Gradient {
  _RecordingNonLinearGradient(List<Color> colors)
    : rects = <Rect>[],
      super(colors: colors);

  final List<Rect> rects;

  @override
  Shader createShader(Rect rect, {TextDirection? textDirection}) {
    rects.add(rect);
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: colors,
    ).createShader(rect, textDirection: textDirection);
  }

  @override
  Gradient scale(double factor) => this;

  @override
  Gradient withOpacity(double opacity) => this;
}

class _FlakyOnceGradient extends LinearGradient {
  _FlakyOnceGradient(List<Color> colors)
    : _threw = [false],
      super(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: colors,
      );

  final List<bool> _threw;

  @override
  Shader createShader(Rect rect, {TextDirection? textDirection}) {
    if (!_threw[0]) {
      _threw[0] = true;
      throw StateError('transient shader creation failure');
    }
    return super.createShader(rect, textDirection: textDirection);
  }
}

class _RecordingCanvas implements Canvas {
  _RecordingCanvas(this.paints);

  final List<Paint> paints;

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {
    paints.add(
      Paint()
        ..color = paint.color
        ..shader = paint.shader
        ..strokeWidth = paint.strokeWidth
        ..maskFilter = paint.maskFilter,
    );
  }

  @override
  void drawRect(Rect rect, Paint paint) {
    paints.add(
      Paint()
        ..color = paint.color
        ..shader = paint.shader
        ..strokeWidth = paint.strokeWidth,
    );
  }

  @override
  void noSuchMethod(Invocation invocation) {}
}

class _RecordingPaintingContext extends PaintingContext {
  _RecordingPaintingContext(
    super._containerLayer,
    this._canvas,
    super.estimatedBounds,
  );

  final Canvas _canvas;

  @override
  Canvas get canvas => _canvas;
}

const _collapsed = [
  ('src', MzTreeNode(depth: 0, hasChildren: true, expanded: false)),
  ('README', MzTreeNode(depth: 0, hasChildren: false, expanded: false)),
];
const _expanded = [
  ('src', MzTreeNode(depth: 0, hasChildren: true, expanded: true)),
  ('b.dart', MzTreeNode(depth: 1, hasChildren: false, expanded: false)),
  ('README', MzTreeNode(depth: 0, hasChildren: false, expanded: false)),
];

// --- Helpers from mz_table_tree_indents_test.dart ---
const _tree = [
  ('src', MzTreeNode(depth: 0, hasChildren: true, expanded: true)),
  ('lib', MzTreeNode(depth: 1, hasChildren: true, expanded: true)),
  ('a.dart', MzTreeNode(depth: 2, hasChildren: false, expanded: false)),
];

const _group = MzTableGroup(
  key: 'g',
  columnId: 'name',
  value: 'East',
  depth: 1,
  count: 1,
  collapsed: false,
);

Widget _app(
  List<Object?> entries, {
  MzTableThemeData theme = const MzTableThemeData(),
  MzTableTree tree = const MzTableTree(),
}) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 300,
        height: 300,
        child: MzTableTheme.merge(
          data: theme.merge(const MzTableThemeData(dataRowHeight: 40)),
          child: MzTable(
            delegate: GroupedRows(
              entries,
              keyOf: (e) => e,
              tree: (e) => {for (final (n, node) in _tree) n: node}[e],
            ),
            columns: [
              MzColumn(
                id: 'name',
                width: const MzColumnWidth.fixed(200),
                text: (i) => '${entries[i]}',
              ),
            ],
            grouping: const MzTableGrouping(),
            tree: tree,
          ),
        ),
      ),
    ),
  ),
);

/// Where the painted name text of the data row at [index] starts.
double _start(WidgetTester tester, int index) =>
    renderRow(tester, dataRow(index)).debugTextRects['name']!.left;

/// Where the label of the group row starts.
double _groupStart(WidgetTester tester) =>
    groupRowRender(tester, 'East').debugTextRects['name']!.left;

// --- Helpers from mz_table_tree_view_test.dart ---
/// The keys off (review list 51: a table that edits takes the keys by
/// default): a press edits at once, as these cases were written for.
const _keysOff = MzTableNavigation.cells(focusMode: MzCellFocusMode.none);

const _m2Collapsed = [
  ('src', MzTreeNode(depth: 0, hasChildren: true, expanded: false)),
  ('README', MzTreeNode(depth: 0, hasChildren: false, expanded: false)),
];
const _m2Expanded = [
  ('src', MzTreeNode(depth: 0, hasChildren: true, expanded: true)),
  ('b.dart', MzTreeNode(depth: 1, hasChildren: false, expanded: false)),
  ('README', MzTreeNode(depth: 0, hasChildren: false, expanded: false)),
];
