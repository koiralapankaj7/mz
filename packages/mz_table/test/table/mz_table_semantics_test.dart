import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzSliverSemantics, MzSliverSemanticsResolver;
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/table/mz_table_semantics.dart'
    show mzApplySemanticsProperties, mzMergeTableSemanticsProperties;

import '../support/table_harness.dart';

String? _allTargetId(MzTableSemanticTarget target) {
  final p = target.scopeId == null ? 't' : target.scopeId!;
  return switch (target) {
    MzTableRootTarget() => '$p.root',
    MzTableHeaderRowTarget() => '$p.header.row',
    MzTableHeaderBandTarget(:final groupId, :final depth) =>
      '$p.band.$depth.$groupId',
    MzTableHeaderCellTarget(:final columnId, :final columnIndex) =>
      '$p.header.cell.$columnId.$columnIndex',
    MzTableHeaderResizeTarget(:final columnId) => '$p.resize.$columnId',
    MzTableHeaderCheckboxTarget() => '$p.header.checkbox',
    MzTableFilterRowTarget() => '$p.filter.row',
    MzTableFilterFieldTarget(:final columnId) => '$p.filter.field.$columnId',
    MzTableRowTarget(
      :final kind,
      :final rowIndex,
      :final rowKey,
      :final groupKey,
      :final depth,
    ) =>
      '$p.row.${kind.name}.$rowIndex.'
          '${rowKey ?? 'nk'}.${groupKey ?? 'ng'}.d$depth',
    MzTableCellTarget(
      :final rowIndex,
      :final rowKey,
      :final columnId,
      :final columnIndex,
    ) =>
      '$p.cell.$rowIndex.${rowKey ?? 'nk'}.$columnId.$columnIndex',
    MzTableRowCheckboxTarget(:final rowIndex, :final rowKey) =>
      '$p.row.checkbox.$rowIndex.${rowKey ?? 'nk'}',
    MzTableRowDragHandleTarget(:final rowIndex, :final rowKey) =>
      '$p.row.drag.$rowIndex.${rowKey ?? 'nk'}',
    MzTableRowDetailsTarget(:final rowIndex, :final rowKey) =>
      '$p.row.details.$rowIndex.${rowKey ?? 'nk'}',
    MzTableCellEditorTarget(:final rowIndex, :final rowKey, :final columnId) =>
      '$p.editor.$rowIndex.${rowKey ?? 'nk'}.$columnId',
    MzTableColumnMenuTarget(:final columnId) => '$p.colmenu.$columnId',
    MzTableColumnPanelTarget() => '$p.colpanel',
    MzTableContextMenuTarget() => '$p.ctxmenu',
    MzTablePagerTarget(:final control) => '$p.pager.${control.name}',
  };
}

List<SemanticsNode> _nodesById(WidgetTester tester, String id) => find.semantics
    .byPredicate(
      (n) => !n.isMergedIntoParent && n.getSemanticsData().identifier == id,
    )
    .evaluate()
    .toList();

void main() {
  group('MzTableSemanticTarget & MzTableSemanticsResolver unit', () {
    test('all 18 target types support value equality, hashCode, toString', () {
      const targets = <MzTableSemanticTarget>[
        MzTableRootTarget(scopeId: 's'),
        MzTableHeaderRowTarget(scopeId: 's'),
        MzTableHeaderBandTarget(scopeId: 's', groupId: 'g', depth: 1),
        MzTableHeaderCellTarget(scopeId: 's', columnId: 'c', columnIndex: 2),
        MzTableHeaderResizeTarget(scopeId: 's', columnId: 'c'),
        MzTableHeaderCheckboxTarget(scopeId: 's'),
        MzTableFilterRowTarget(scopeId: 's'),
        MzTableFilterFieldTarget(scopeId: 's', columnId: 'c'),
        MzTableRowTarget(
          scopeId: 's',
          kind: MzTableRowSemanticKind.group,
          rowIndex: 3,
          rowKey: 'rk',
          groupKey: 'gk',
          depth: 2,
        ),
        MzTableCellTarget(
          scopeId: 's',
          rowIndex: 3,
          rowKey: 'rk',
          columnId: 'c',
          columnIndex: 1,
        ),
        MzTableRowCheckboxTarget(scopeId: 's', rowIndex: 3, rowKey: 'rk'),
        MzTableRowDragHandleTarget(scopeId: 's', rowIndex: 3, rowKey: 'rk'),
        MzTableRowDetailsTarget(scopeId: 's', rowIndex: 3, rowKey: 'rk'),
        MzTableCellEditorTarget(
          scopeId: 's',
          rowIndex: 3,
          rowKey: 'rk',
          columnId: 'c',
        ),
        MzTableColumnMenuTarget(scopeId: 's', columnId: 'c'),
        MzTableColumnPanelTarget(scopeId: 's'),
        MzTableContextMenuTarget(scopeId: 's'),
        MzTablePagerTarget(scopeId: 's', control: MzTablePagerControl.pageJump),
      ];
      expect(targets, hasLength(18));
      expect(MzTableRowSemanticKind.values, hasLength(5));
      expect(MzTablePagerControl.values, hasLength(8));
      for (final target in targets) {
        expect(target, equals(target));
        expect(target.hashCode, isA<int>());
        expect(target.toString(), contains('s'));
        expect(_allTargetId(target), isNotNull);
      }
      expect(
        const MzTableCellTarget(
          scopeId: 's',
          rowIndex: 0,
          rowKey: 'k0',
          columnId: 'a',
          columnIndex: 0,
        ),
        equals(
          const MzTableCellTarget(
            scopeId: 's',
            rowIndex: 0,
            rowKey: 'k0',
            columnId: 'a',
            columnIndex: 0,
          ),
        ),
      );
      expect(
        const MzTableCellTarget(
          scopeId: 's',
          rowIndex: 0,
          columnId: 'a',
          columnIndex: 0,
        ),
        isNot(
          equals(
            const MzTableCellTarget(
              scopeId: 's',
              rowIndex: 1,
              columnId: 'a',
              columnIndex: 0,
            ),
          ),
        ),
      );
    });

    test('merge precedence, field merge, customSemanticsActions, disabled', () {
      var parentCalls = 0;
      const a1 = CustomSemanticsAction(label: 'One');
      const a2 = CustomSemanticsAction(label: 'Two');
      const a3 = CustomSemanticsAction(label: 'Three');
      void f1() {}
      void f2() {}
      void f2Child() {}
      void f3() {}

      final parent = MzTableSemanticsResolver((target) {
        parentCalls++;
        return switch (target) {
          MzTableRootTarget() => SemanticsProperties(
            identifier: 'root.table',
            hint: 'root-hint',
            tooltip: 'root-tip',
            customSemanticsActions: {a1: f1, a2: f2},
          ),
          MzTableHeaderRowTarget() => const SemanticsProperties(
            identifier: 'root.hdr',
          ),
          _ => null,
        };
      });

      final child = MzTableSemanticsResolver(
        (target) => switch (target) {
          MzTableRootTarget() => SemanticsProperties(
            identifier: 'child.table',
            customSemanticsActions: {a2: f2Child, a3: f3},
          ),
          _ => null,
        },
      );

      final merged = MzTableSemanticsResolver.merge(parent, child)!;
      final root = merged.resolve(const MzTableRootTarget())!;
      expect(root.identifier, 'child.table');
      expect(root.hint, 'root-hint');
      expect(root.tooltip, 'root-tip');
      expect(root.customSemanticsActions, {a1: f1, a2: f2Child, a3: f3});

      // Fallback when child returns null.
      expect(
        merged.resolve(const MzTableHeaderRowTarget())?.identifier,
        'root.hdr',
      );

      // .disabled short-circuits without calling parent.
      parentCalls = 0;
      final disabled = MzTableSemanticsResolver.merge(
        parent,
        MzTableSemanticsResolver.disabled,
      )!;
      expect(disabled.isDisabled, isTrue);
      expect(disabled.resolve(const MzTableRootTarget()), isNull);
      expect(parentCalls, 0);

      // Field merge attributed vs plain + validationResult.
      final pMerged = mzMergeTableSemanticsProperties(
        const SemanticsProperties(
          label: 'Plain',
          hint: 'Base hint',
          validationResult: SemanticsValidationResult.invalid,
        ),
        SemanticsProperties(attributedLabel: AttributedString('Rich')),
      );
      expect(pMerged.label, isNull);
      expect(pMerged.attributedLabel?.string, 'Rich');
      expect(pMerged.hint, 'Base hint');
      expect(pMerged.validationResult, SemanticsValidationResult.invalid);
    });

    test('mzApplySemanticsProperties preserves structural role & boundary', () {
      final config = SemanticsConfiguration()
        ..isSemanticBoundary = true
        ..explicitChildNodes = true
        ..role = SemanticsRole.cell
        ..label = 'Built-in cell'
        ..textDirection = TextDirection.ltr;

      mzApplySemanticsProperties(
        config,
        const SemanticsProperties(
          identifier: 'cell.0.name',
          role: SemanticsRole.dialog,
          hint: 'Extra',
        ),
        textDirection: TextDirection.ltr,
        preserveRole: true,
        preserveBoundary: true,
      );

      expect(config.identifier, 'cell.0.name');
      expect(config.label, 'Built-in cell');
      expect(config.hint, 'Extra');
      expect(config.role, SemanticsRole.cell);
      expect(config.isSemanticBoundary, isTrue);
      expect(config.explicitChildNodes, isTrue);
    });
  });

  group('Zero overhead & live activation', () {
    testWidgets(
      '0 resolver calls when semantics is OFF, activates live when turned ON',
      semanticsEnabled: false,
      (tester) async {
        var calls = 0;
        await pumpApp(
          tester,
          MzTableSemantics(
            scopeId: 'orders',
            resolver: MzTableSemanticsResolver((target) {
              calls++;
              final id = _allTargetId(target);
              return id == null ? null : SemanticsProperties(identifier: id);
            }),
            child: MzTable.builder(
              rowCount: 3,
              rowKey: (i) => 'r$i',
              columns: [
                MzColumn(id: 'name', title: 'Name', text: (i) => 'Row $i'),
                MzColumn(
                  id: 'badge',
                  title: 'Badge',
                  cellBuilder: (_, v) => Text('B${v.row}'),
                ),
              ],
              selection: MzTableSelection.rows(
                selected: MzSelectedRows.none,
                onChanged: (_) {},
                checkboxColumn: const MzCheckboxColumn(),
              ),
              filtering: MzTableFiltering(onChanged: (_) {}),
              columnResizing: MzColumnResizing(onResize: (_) {}),
              rowReordering: MzRowReordering(
                pickup: MzRowPickup.handle,
                onReorder: (_) {},
              ),
              rowDetails: MzRowDetails(
                expanded: const {'r0'},
                builder: (_, i) => Text('Detail $i'),
              ),
              footer: const MzTableFooter.totals(totals: {}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(calls, 0);

        final handle = tester.ensureSemantics();
        try {
          await tester.pump();
          expect(calls, greaterThan(0));
          expect(_nodesById(tester, 'orders.root'), hasLength(1));
          expect(_nodesById(tester, 'orders.header.row'), hasLength(1));
          expect(_nodesById(tester, 'orders.header.checkbox'), hasLength(1));
          expect(_nodesById(tester, 'orders.filter.row'), hasLength(1));
          expect(_nodesById(tester, 'orders.filter.field.name'), hasLength(1));
          expect(
            _nodesById(tester, 'orders.row.data.0.r0.ng.d0'),
            hasLength(1),
          );
          expect(_nodesById(tester, 'orders.cell.0.r0.name.2'), hasLength(1));
          expect(_nodesById(tester, 'orders.row.checkbox.0.r0'), hasLength(1));
          expect(_nodesById(tester, 'orders.row.drag.0.r0'), hasLength(1));
          expect(_nodesById(tester, 'orders.row.details.0.r0'), hasLength(1));
        } finally {
          handle.dispose();
        }
      },
    );
  });

  group('All 18 semantic targets & invariants', () {
    testWidgets(
      'header bands, header cells, resize, checkbox, painted + widget cells, '
      'drag handle, details, filter row, footer, and nested widget children',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          await pumpApp(
            tester,
            // Also verify ancestor MzSliverSemantics does NOT interfere with
            // MzSliverTable's table -> row structural invariant.
            MzSliverSemantics(
              resolver: MzSliverSemanticsResolver.identifiers(
                (_) => 'should.not.break.table',
              ),
              child: MzTableSemantics(
                resolver: MzTableSemanticsResolver((target) {
                  // Intentionally try to supply a non-table role to verify
                  // structural table/row/cell roles are guarded.
                  return SemanticsProperties(
                    identifier: _allTargetId(target),
                    label: target is MzTableRowDragHandleTarget
                        ? 'Drag row ${target.rowIndex}'
                        : null,
                    role: SemanticsRole.dialog,
                  );
                }),
                child: MzTable.builder(
                  semanticsId: 'grid',
                  rowCount: 2,
                  rowKey: (i) => 'k$i',
                  columns: [
                    MzColumnGroup(
                      id: 'person',
                      label: 'Person',
                      children: [
                        MzColumn(
                          id: 'name',
                          title: 'Name',
                          width: const MzColumnWidth.resizable(140),
                          text: (i) => 'Alice $i',
                        ),
                        MzColumn(
                          id: 'action',
                          title: 'Action',
                          width: const MzColumnWidth.fixed(140),
                          cellBuilder: (_, v) => Semantics(
                            identifier: 'inner.btn.${v.row}',
                            button: true,
                            label: 'Open ${v.row}',
                            child: Text('Open ${v.row}'),
                          ),
                        ),
                      ],
                    ),
                  ],
                  selection: MzTableSelection.rows(
                    selected: const MzSelectedRows({'k0'}),
                    onChanged: (_) {},
                    checkboxColumn: const MzCheckboxColumn(),
                  ),
                  sorting: MzTableSorting(sortKeys: const [], onSort: (_) {}),
                  filtering: MzTableFiltering(onChanged: (_) {}),
                  columnResizing: MzColumnResizing(onResize: (_) {}),
                  columnReordering: MzColumnReordering(onReorder: (_) {}),
                  rowReordering: MzRowReordering(
                    pickup: MzRowPickup.handle,
                    onReorder: (_) {},
                  ),
                  rowDetails: MzRowDetails(
                    expanded: const {'k0'},
                    builder: (_, i) => Text('Details for $i'),
                  ),
                  footer: const MzTableFooter.totals(
                    label: 'Summary',
                    totals: {},
                  ),
                ),
              ),
            ),
          );

          // Structural roles preserved despite resolver returning dialog.
          final rootNodes = _nodesById(tester, 'grid.root');
          expect(rootNodes, hasLength(1));
          expect(rootNodes.single.getSemanticsData().role, SemanticsRole.table);

          expect(
            _nodesById(
              tester,
              'grid.header.row',
            ).single.getSemanticsData().role,
            SemanticsRole.row,
          );
          expect(
            _nodesById(
              tester,
              'grid.band.0.person',
            ).single.getSemanticsData().role,
            SemanticsRole.columnHeader,
          );
          expect(
            _nodesById(
              tester,
              'grid.header.cell.name.2',
            ).single.getSemanticsData().role,
            SemanticsRole.columnHeader,
          );
          expect(_nodesById(tester, 'grid.resize.name'), hasLength(1));
          expect(_nodesById(tester, 'grid.header.checkbox'), hasLength(1));
          expect(_nodesById(tester, 'grid.filter.row'), hasLength(1));
          expect(_nodesById(tester, 'grid.filter.field.name'), hasLength(1));

          // Data row + painted cell + widget cell with nested child node.
          expect(
            _nodesById(
              tester,
              'grid.row.data.0.k0.ng.d0',
            ).single.getSemanticsData().role,
            SemanticsRole.row,
          );
          final paintedCell = _nodesById(tester, 'grid.cell.0.k0.name.2');
          expect(paintedCell, hasLength(1));
          expect(paintedCell.single.getSemanticsData().label, 'Alice 0');
          expect(
            paintedCell.single.getSemanticsData().role,
            SemanticsRole.cell,
          );

          final widgetCell = _nodesById(tester, 'grid.cell.0.k0.action.3');
          expect(widgetCell, hasLength(1));
          expect(widgetCell.single.getSemanticsData().role, SemanticsRole.cell);
          var hasInnerBtn = false;
          widgetCell.single.visitChildren((child) {
            if (child.getSemanticsData().identifier == 'inner.btn.0') {
              hasInnerBtn = true;
            }
            return true;
          });
          expect(hasInnerBtn, isTrue);

          // Row checkbox, drag handle, details, table footer.
          expect(_nodesById(tester, 'grid.row.checkbox.0.k0'), hasLength(1));
          expect(_nodesById(tester, 'grid.row.drag.0.k0'), hasLength(1));
          expect(_nodesById(tester, 'grid.row.details.0.k0'), hasLength(1));
          expect(
            _nodesById(tester, 'grid.row.footer.-1.nk.ng.d0'),
            hasLength(1),
          );

          // Ancestor MzSliverSemantics did not leak into table.
          expect(_nodesById(tester, 'should.not.break.table'), isEmpty);

          // labeledTapTargetGuideline passes with sorting + resize + reorder +
          // MzTableSemantics active.
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'labeledTapTargetGuideline passes with sorting + column resize + '
      'column reorder + MzTableSemantics.identifiers',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          await pumpApp(
            tester,
            MzTableSemantics(
              scopeId: 'a11y',
              resolver: const MzTableSemanticsResolver.identifiers(
                _allTargetId,
              ),
              child: MzTable.builder(
                rowCount: 3,
                columns: [
                  MzColumn(
                    id: 'name',
                    title: 'Name',
                    width: const MzColumnWidth.resizable(160),
                    text: (i) => 'Row $i',
                  ),
                  MzColumn(
                    id: 'age',
                    title: 'Age',
                    width: const MzColumnWidth.resizable(120),
                    text: (i) => '${20 + i}',
                  ),
                ],
                sorting: MzTableSorting(sortKeys: const [], onSort: (_) {}),
                columnResizing: MzColumnResizing(onResize: (_) {}),
                columnReordering: MzColumnReordering(onReorder: (_) {}),
              ),
            ),
          );
          expect(_nodesById(tester, 'a11y.root'), hasLength(1));
          expect(_nodesById(tester, 'a11y.header.cell.name.0'), hasLength(1));
          expect(_nodesById(tester, 'a11y.resize.name'), hasLength(1));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets('row kinds: group (groupKey & depth), placeholder, custom, and '
        'tree depth', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        final delegate = _SpecialRowsDelegate();
        await pumpApp(
          tester,
          MzTableSemantics(
            scopeId: 'kinds',
            resolver: const MzTableSemanticsResolver.identifiers(_allTargetId),
            child: MzTable(
              delegate: delegate,
              columns: [
                MzColumn(id: 'name', title: 'Name', text: (i) => 'Row $i'),
              ],
              grouping: MzTableGrouping(
                groupedColumns: const ['name'],
                onExpansionChanged: (_) {},
              ),
              tree: MzTableTree(onExpansionChanged: (_) {}),
              placeholder: const MzTablePlaceholder(),
            ),
          ),
        );

        expect(
          _nodesById(tester, 'kinds.row.group.0.g0.grp-a.d1'),
          hasLength(1),
        );
        expect(
          _nodesById(tester, 'kinds.row.data.1.d1.grp-a.d2'),
          hasLength(1),
        );
        expect(
          _nodesById(tester, 'kinds.row.placeholder.2.p2.ng.d0'),
          hasLength(1),
        );
        expect(_nodesById(tester, 'kinds.row.custom.0.nk.ng.d0'), hasLength(1));
      } finally {
        handle.dispose();
      }
    });

    testWidgets('active cell editor emits MzTableCellEditorTarget', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        final controller = MzTableController();
        addTearDown(controller.dispose);

        await pumpApp(
          tester,
          MzTableSemantics(
            scopeId: 'edit',
            resolver: const MzTableSemanticsResolver.identifiers(_allTargetId),
            child: MzTable.builder(
              controller: controller,
              rowCount: 2,
              rowKey: (i) => 'r$i',
              columns: [
                MzColumn(
                  id: 'title',
                  title: 'Title',
                  text: (i) => 'Title $i',
                  editor: (_, cell, draft) =>
                      MzCellTextEditor(cell: cell, draft: draft),
                ),
              ],
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(onEdit: (_) {}),
            ),
          ),
        );

        // Double-tap row 1 cell to open inline editor.
        final cellCenter = cellRect(tester, dataRow(1), 'title')!.center;
        await tester.tapAt(cellCenter);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(cellCenter);
        await tester.pumpAndSettle();

        expect(_nodesById(tester, 'edit.editor.1.r1.title'), hasLength(1));
      } finally {
        handle.dispose();
      }
    });

    testWidgets('overlays & popups inherit widget-level semantics and scopeId '
        '(column menu, context menu, column panel, filter dialog)', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        await pumpApp(
          tester,
          MzMaterialTableTheme(
            child: MzTableSemantics(
              scopeId: 'root',
              resolver: MzTableSemanticsResolver.identifiers(
                (t) => 'root.${_allTargetId(t)}',
              ),
              child: MzTable.builder(
                semanticsId: 'orders',
                semantics: const MzTableSemanticsResolver.identifiers(
                  _allTargetId,
                ),
                rowCount: 2,
                rowKey: (i) => 'o$i',
                columns: [
                  MzColumn(
                    id: 'name',
                    title: 'Name',
                    width: const MzColumnWidth.fixed(180),
                    text: (i) => 'Order $i',
                  ),
                ],
                clipboard: const MzTableClipboard(),
                sorting: MzTableSorting(sortKeys: const [], onSort: (_) {}),
                filtering: MzTableFiltering(
                  onChanged: (_) {},
                  countsFor: (_) => const {'Order 0': 1, 'Order 1': 1},
                ),
                columnHiding: MzColumnHiding(onChanged: (_) {}),
                columnMenu: const MzColumnMenu(
                  filterDialog: true,
                  columnChooser: true,
                  checklist: MzValueChecklist(),
                ),
                contextMenuBuilder: (_, details) =>
                    MzTableContextMenu(details: details),
              ),
            ),
          ),
        );

        // 1. Open row context menu via secondary tap on row 0.
        final row0Center = cellRect(tester, dataRow(0), 'name')!.center;
        await tester.tapAt(row0Center, buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        expect(_nodesById(tester, 'orders.ctxmenu'), hasLength(1));

        // Close context menu via Escape.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        // 2. Open column menu via secondary tap on header cell 'Name'.
        final headerCenter = cellRect(tester, headerRow(), 'name')!.center;
        await tester.tapAt(headerCenter, buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        expect(_nodesById(tester, 'orders.colmenu.name'), hasLength(1));

        // 3. Open Material Filter dialog from the column menu -> verify
        // MzTableFilterFieldTarget inherits widget-level 'orders' semantics!
        await tester.tap(find.text('Filter…'));
        await tester.pumpAndSettle();
        expect(_nodesById(tester, 'orders.filter.field.name'), hasLength(1));

        // Close dialog.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        // 4. Open column chooser panel from column menu -> verify
        // MzTableColumnPanelTarget inherits widget-level 'orders' semantics!
        await tester.tapAt(headerCenter, buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Columns…'));
        await tester.pumpAndSettle();
        expect(_nodesById(tester, 'orders.colpanel'), hasLength(1));
      } finally {
        handle.dispose();
      }
    });

    testWidgets(
      'MzColumnPanel side sheet via showMzColumnPanel & MzTablePager controls',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          final columns = <MzColumnNode>[
            MzColumn(id: 'a', title: 'A', text: (i) => '$i'),
          ];
          await pumpApp(
            tester,
            MzMaterialTableTheme(
              child: MzTableSemantics(
                scopeId: 'inv',
                resolver: const MzTableSemanticsResolver.identifiers(
                  _allTargetId,
                ),
                child: Column(
                  children: [
                    Builder(
                      builder: (context) => ElevatedButton(
                        onPressed: () {
                          showMzColumnPanel(
                            context: context,
                            builder: (_, close) => MzColumnPanel(
                              columns: columns,
                              hiding: MzColumnHiding(onChanged: (_) {}),
                              onClose: close,
                            ),
                          );
                        },
                        child: const Text('Open Panel'),
                      ),
                    ),
                    MzTablePager(
                      page: 1,
                      pageSize: 10,
                      totalRows: 50,
                      pageSizes: const [10, 25, 50],
                      onPageChanged: (_) {},
                      onPageSizeChanged: (_) {},
                    ),
                  ],
                ),
              ),
            ),
          );

          expect(_nodesById(tester, 'inv.pager.pager'), hasLength(1));
          expect(_nodesById(tester, 'inv.pager.pageSize'), hasLength(1));
          expect(_nodesById(tester, 'inv.pager.summary'), hasLength(1));
          expect(_nodesById(tester, 'inv.pager.first'), hasLength(1));
          expect(_nodesById(tester, 'inv.pager.previous'), hasLength(1));
          expect(_nodesById(tester, 'inv.pager.next'), hasLength(1));
          expect(_nodesById(tester, 'inv.pager.last'), hasLength(1));

          // Open side sheet and verify MzTableSemantics propagated via
          // InheritedTheme.capture.
          await tester.tap(find.text('Open Panel'));
          await tester.pumpAndSettle();
          expect(_nodesById(tester, 'inv.colpanel'), hasLength(1));
        } finally {
          handle.dispose();
        }
      },
    );
  });

  group('Precedence, dynamic updates, opt-out, and ExcludeSemantics', () {
    testWidgets(
      'dynamic rowKey/rowIndex live updates without remounting stateful cells',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          var rows = ['alpha', 'beta'];
          var mounts = 0;

          Widget buildTable() => MzTableSemantics(
            scopeId: 'dyn',
            resolver: const MzTableSemanticsResolver.identifiers(_allTargetId),
            child: MzTable.builder(
              rowCount: rows.length,
              rowKey: (i) => rows[i],
              indexOfRowKey: (k) {
                final idx = rows.indexOf(k as String);
                return idx < 0 ? null : idx;
              },
              columns: [
                MzColumn(id: 'name', title: 'Name', text: (i) => rows[i]),
                MzColumn(
                  id: 'stateful',
                  title: 'Stateful',
                  cellBuilder: (_, v) => _StatefulCell(
                    key: ValueKey(v.rowKey),
                    onMount: () => mounts++,
                  ),
                ),
              ],
              rowReordering: MzRowReordering(
                pickup: MzRowPickup.handle,
                onReorder: (_) {},
              ),
            ),
          );

          await pumpApp(tester, buildTable());
          expect(mounts, 2);
          expect(_nodesById(tester, 'dyn.cell.0.alpha.name.1'), hasLength(1));
          expect(
            _nodesById(tester, 'dyn.cell.0.alpha.stateful.2'),
            hasLength(1),
          );
          expect(_nodesById(tester, 'dyn.row.drag.0.alpha'), hasLength(1));
          expect(_nodesById(tester, 'dyn.cell.1.beta.name.1'), hasLength(1));

          // Swap order -> rows keep their mounted stateful cells (mounts stays
          // 2!) while row/cell/drag-handle semantics update live.
          rows = ['beta', 'alpha'];
          await pumpApp(tester, buildTable());
          expect(mounts, 2);
          expect(_nodesById(tester, 'dyn.cell.0.beta.name.1'), hasLength(1));
          expect(
            _nodesById(tester, 'dyn.cell.0.beta.stateful.2'),
            hasLength(1),
          );
          expect(_nodesById(tester, 'dyn.row.drag.0.beta'), hasLength(1));
          expect(_nodesById(tester, 'dyn.cell.1.alpha.name.1'), hasLength(1));
          expect(_nodesById(tester, 'dyn.row.drag.1.alpha'), hasLength(1));
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'Widget > Subtree .merge > Root field merge and .disabled opt-out',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          var rootCalls = 0;
          await pumpApp(
            tester,
            MzTableSemantics(
              scopeId: 'root',
              resolver: MzTableSemanticsResolver((target) {
                rootCalls++;
                return switch (target) {
                  MzTableRootTarget() => const SemanticsProperties(
                    identifier: 'root.table',
                    hint: 'root-hint',
                    tooltip: 'root-tip',
                  ),
                  MzTableHeaderRowTarget() => const SemanticsProperties(
                    identifier: 'root.header',
                  ),
                  _ => null,
                };
              }),
              child: Column(
                children: [
                  Expanded(
                    child: MzTableSemantics.merge(
                      resolver: MzTableSemanticsResolver(
                        (target) => switch (target) {
                          MzTableRootTarget() => const SemanticsProperties(
                            hint: 'sub-hint',
                          ),
                          _ => null,
                        },
                      ),
                      child: MzTable.builder(
                        semantics: MzTableSemanticsResolver(
                          (target) => switch (target) {
                            MzTableRootTarget() => const SemanticsProperties(
                              identifier: 'widget.table',
                            ),
                            _ => null,
                          },
                        ),
                        rowCount: 1,
                        columns: [
                          MzColumn(id: 'a', title: 'A', text: (_) => 'v'),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: MzTable.builder(
                      semantics: MzTableSemanticsResolver.disabled,
                      rowCount: 1,
                      columns: [
                        MzColumn(id: 'b', title: 'B', text: (_) => 'v'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );

          final widgetTable = _nodesById(tester, 'widget.table');
          expect(widgetTable, hasLength(1));
          final data = widgetTable.single.getSemanticsData();
          expect(data.identifier, 'widget.table');
          expect(data.hint, 'sub-hint');
          expect(data.tooltip, 'root-tip');

          // Target-level fallback: header came from root resolver.
          expect(_nodesById(tester, 'root.header'), hasLength(1));
          // Disabled table produced no root.table node.
          expect(_nodesById(tester, 'root.table'), isEmpty);
          expect(rootCalls, greaterThan(0));
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'ExcludeSemantics suppresses table semantics nodes completely',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          await pumpApp(
            tester,
            MzTableSemantics(
              scopeId: 'hidden',
              resolver: const MzTableSemanticsResolver.identifiers(
                _allTargetId,
              ),
              child: ExcludeSemantics(
                child: MzTable.builder(
                  rowCount: 2,
                  columns: [
                    MzColumn(id: 'name', title: 'Name', text: (i) => 'R$i'),
                  ],
                ),
              ),
            ),
          );

          expect(_nodesById(tester, 'hidden.root'), isEmpty);
          expect(_nodesById(tester, 'hidden.header.row'), isEmpty);
          expect(_nodesById(tester, 'hidden.cell.0.nk.name.0'), isEmpty);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'painted cell semantics label is immediately populated after inline '
      'edit commit and cancel',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          final rows = ['Initial Title', 'Second Row'];

          await pumpApp(
            tester,
            StatefulBuilder(
              builder: (context, setState) => MzTableSemantics(
                scopeId: 'edit',
                resolver: const MzTableSemanticsResolver.identifiers(
                  _allTargetId,
                ),
                child: MzTable.builder(
                  rowCount: rows.length,
                  rowKey: (i) => 'r$i',
                  navigation: const MzTableNavigation.cells(),
                  editing: MzTableEditing(
                    onEdit: (event) {
                      if (event case MzCellEditEnd(
                        cancelled: false,
                        :final row,
                        :final value,
                      )) {
                        setState(() => rows[row] = value! as String);
                      }
                    },
                  ),
                  columns: [
                    MzColumn(
                      id: 'title',
                      title: 'Title',
                      width: const MzColumnWidth.fixed(200),
                      text: (i) => rows[i],
                      editor: (ctx, cell, draft) =>
                          MzCellTextEditor(cell: cell, draft: draft),
                    ),
                  ],
                ),
              ),
            ),
          );

          SemanticsNode cellNode() =>
              _nodesById(tester, 'edit.cell.0.r0.title.0').single;
          expect(cellNode().getSemanticsData().label, 'Initial Title');

          // Double-tap painted cell to enter inline edit mode.
          Future<void> openEditor() async {
            final center = cellRect(tester, dataRow(0), 'title')!.center;
            await tester.tapAt(center);
            await tester.pump(const Duration(milliseconds: 50));
            await tester.tapAt(center);
            await tester.pumpAndSettle();
          }

          await openEditor();
          expect(_nodesById(tester, 'edit.editor.0.r0.title'), hasLength(1));

          // Commit a new value via Enter.
          await tester.enterText(find.byType(EditableText), 'Committed Title');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();

          expect(cellNode().getSemanticsData().label, 'Committed Title');

          // Enter edit mode again and cancel (same text unchanged) -> painted
          // cell label must still be restored immediately, not empty!
          await openEditor();
          expect(_nodesById(tester, 'edit.editor.0.r0.title'), hasLength(1));
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();

          expect(cellNode().getSemanticsData().label, 'Committed Title');
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'identifier-only updates on table root, row, painted cell, checkbox, '
      'and MzTableSemanticsSlot flush SemanticsOwner updates without '
      'remounting stateful children',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          var rootId = 'root.v1';
          var rowId = 'row.v1';
          var cellId = 'cell.v1';
          var cbId = 'cb.v1';
          var selectAllId = 'selectall.v1';
          var widgetCellMounts = 0;

          Widget buildTree() => MzTableSemantics(
            resolver: MzTableSemanticsResolver.identifiers(
              (t) => switch (t) {
                MzTableRootTarget() => rootId,
                MzTableRowTarget() => rowId,
                MzTableCellTarget(:final columnId) =>
                  columnId == 'name' ? cellId : null,
                MzTableRowCheckboxTarget() => cbId,
                MzTableHeaderCheckboxTarget() => selectAllId,
                _ => null,
              },
            ),
            child: MzTable.builder(
              rowCount: 1,
              rowKey: (_) => 'k0',
              selection: MzTableSelection.rows(
                selected: MzSelectedRows.none,
                onChanged: (_) {},
                checkboxColumn: const MzCheckboxColumn(),
              ),
              columns: [
                MzColumn(id: 'name', title: 'Name', text: (_) => 'Alice'),
                MzColumn(
                  id: 'widget',
                  title: 'Widget',
                  cellBuilder: (_, _) => _StatefulCell(
                    key: const ValueKey('stateful-cell'),
                    onMount: () => widgetCellMounts++,
                  ),
                ),
              ],
            ),
          );

          await pumpApp(tester, buildTree());
          expect(_nodesById(tester, 'root.v1'), hasLength(1));
          expect(_nodesById(tester, 'row.v1'), hasLength(1));
          expect(_nodesById(tester, 'cell.v1'), hasLength(1));
          expect(_nodesById(tester, 'cb.v1'), hasLength(1));
          expect(_nodesById(tester, 'selectall.v1'), hasLength(1));
          expect(widgetCellMounts, 1);

          var semanticsUpdates = 0;
          final owner = tester
              .renderObject(find.byType(MzTable))
              .owner!
              .semanticsOwner!;
          void onUpdate() => semanticsUpdates++;
          owner.addListener(onUpdate);
          addTearDown(() => owner.removeListener(onUpdate));

          // 1. Table root (RenderMzTableNode).
          rootId = 'root.v2';
          await pumpApp(tester, buildTree());
          expect(semanticsUpdates, greaterThan(0));
          expect(_nodesById(tester, 'root.v2'), hasLength(1));
          expect(widgetCellMounts, 1);

          // 2. Row node (RenderMzTableRow).
          semanticsUpdates = 0;
          rowId = 'row.v2';
          await pumpApp(tester, buildTree());
          expect(semanticsUpdates, greaterThan(0));
          expect(_nodesById(tester, 'row.v2'), hasLength(1));
          expect(widgetCellMounts, 1);

          // 3. Painted cell node (MzRowSemantics._cellNodes).
          semanticsUpdates = 0;
          cellId = 'cell.v2';
          await pumpApp(tester, buildTree());
          expect(semanticsUpdates, greaterThan(0));
          expect(_nodesById(tester, 'cell.v2'), hasLength(1));
          expect(widgetCellMounts, 1);

          // 4. Painted checkbox node (MzRowSemantics._checkboxNode).
          semanticsUpdates = 0;
          cbId = 'cb.v2';
          await pumpApp(tester, buildTree());
          expect(semanticsUpdates, greaterThan(0));
          expect(_nodesById(tester, 'cb.v2'), hasLength(1));
          expect(widgetCellMounts, 1);

          // 5. Slot node (RenderMzTableSemanticsSlot via header checkbox).
          semanticsUpdates = 0;
          selectAllId = 'selectall.v2';
          await pumpApp(tester, buildTree());
          expect(semanticsUpdates, greaterThan(0));
          expect(_nodesById(tester, 'selectall.v2'), hasLength(1));
          expect(widgetCellMounts, 1);
        } finally {
          handle.dispose();
        }
      },
    );

    for (final layout in MzBandLayout.values) {
      testWidgets(
        'empty band-row filler cells above ungrouped columns do not emit '
        'silent columnHeader nodes (${layout.name})',
        (tester) async {
          final handle = tester.ensureSemantics();
          try {
            await pumpApp(
              tester,
              MzTableTheme.merge(
                data: MzTableThemeData(
                  headerCellTheme: MzTableHeaderCellThemeData(
                    bandLayout: layout,
                  ),
                ),
                child: MzTable.builder(
                  rowCount: 1,
                  columns: [
                    MzColumn(
                      id: 'key',
                      title: 'Key',
                      width: const MzColumnWidth.fixed(100),
                      text: (_) => 'K1',
                    ),
                    MzColumn(
                      id: 'title',
                      title: 'Title',
                      width: const MzColumnWidth.fixed(120),
                      text: (_) => 'Task',
                    ),
                    MzColumnGroup(
                      id: 'sched',
                      label: 'Schedule & Cost',
                      collapsible: true,
                      children: [
                        MzColumn(
                          id: 'due',
                          title: 'Due',
                          width: const MzColumnWidth.fixed(100),
                          text: (_) => 'May 1',
                        ),
                        MzColumn(
                          id: 'budget',
                          title: 'Budget',
                          width: const MzColumnWidth.fixed(100),
                          text: (_) => r'$10',
                        ),
                      ],
                    ),
                    MzColumn(
                      id: 'status',
                      title: 'Status',
                      width: const MzColumnWidth.fixed(100),
                      text: (_) => 'Open',
                    ),
                  ],
                  header: MzTableHeader(onFoldChanged: (_) {}),
                ),
              ),
              size: const Size(700, 300),
            );

            bool hasAccessibleName(SemanticsNode node) {
              if (node.getSemanticsData().label.isNotEmpty) return true;
              var named = false;
              node.visitChildren((child) {
                if (hasAccessibleName(child)) named = true;
                return !named;
              });
              return named;
            }

            final headers = find.semantics
                .byPredicate(
                  (node) =>
                      node.getSemanticsData().role ==
                      SemanticsRole.columnHeader,
                )
                .evaluate()
                .toList();
            // 1 real band group header ('Schedule & Cost') + 5 leaf column
            // headers ('Key', 'Title', 'Due', 'Budget', 'Status') = 6.
            // None of the 3 ungrouped band filler slots may emit a silent
            // columnHeader node.
            expect(headers, hasLength(6));
            for (final header in headers) {
              expect(
                hasAccessibleName(header),
                isTrue,
                reason: 'Found silent empty columnHeader node: $header',
              );
            }
          } finally {
            handle.dispose();
          }
        },
      );
    }
  });
}

class _StatefulCell extends StatefulWidget {
  const _StatefulCell({required this.onMount, super.key});
  final VoidCallback onMount;

  @override
  State<_StatefulCell> createState() => _StatefulCellState();
}

class _StatefulCellState extends State<_StatefulCell> {
  @override
  void initState() {
    super.initState();
    widget.onMount();
  }

  @override
  Widget build(BuildContext context) => const Text('Cell');
}

class _SpecialRowsDelegate extends MzTableDelegate {
  @override
  int get rowCount => 4;

  @override
  Object? rowKey(int index) => switch (index) {
    0 => 'g0',
    1 => 'd1',
    2 => 'p2',
    3 => 'c3',
    _ => null,
  };

  @override
  MzTableRowKind rowKindAt(int index) => switch (index) {
    0 => const MzTableRowKind.group(level: 0),
    1 => MzTableRowKind.row,
    2 => MzTableRowKind.placeholder,
    3 => MzTableRowKind.custom,
    _ => MzTableRowKind.row,
  };

  @override
  MzTableGroup? groupAt(int index) => index == 0
      ? const MzTableGroup(
          key: 'grp-a',
          columnId: 'name',
          value: 'Group A',
          depth: 1,
          count: 1,
          collapsed: false,
        )
      : null;

  @override
  int? groupRowOf(int index) => index == 1 ? 0 : null;

  @override
  MzTreeNode? treeAt(int index) => index == 1
      ? const MzTreeNode(depth: 2, expanded: false, hasChildren: false)
      : null;

  @override
  Widget? buildSpecialRow(
    BuildContext context,
    int index,
    MzTableRowKind kind,
  ) => kind == MzTableRowKind.custom
      ? MzTableRow.cells(
          plan: MzSliverTable.planOf(context),
          cellText: (_) => 'Custom',
        )
      : null;
}
