import 'dart:async';

import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show
        MzSliverSemantics,
        MzSliverSemanticsResolver,
        mzApplySemanticsProperties,
        mzMergeSemanticsProperties;
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';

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
      final pMerged = mzMergeSemanticsProperties(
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
                          unawaited(
                            showMzColumnPanel(
                              context: context,
                              builder: (_, close) => MzColumnPanel(
                                columns: columns,
                                hiding: MzColumnHiding(onChanged: (_) {}),
                                onClose: close,
                              ),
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
      'and MzSemanticsAnnotation flush SemanticsOwner updates without '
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

          // 5. Annotation node (RenderMzSemanticsAnnotation via header
          // checkbox).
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

    testWidgets('a header without words has a name for a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        await pumpApp(
          tester,
          MzTable.builder(
            rowCount: 1,
            rowKey: (row) => row,
            navigation: const MzTableNavigation.cells(),
            rowReordering: MzRowReordering(
              pickup: MzRowPickup.handle,
              onReorder: (_) {},
            ),
            columns: [
              MzColumn(id: 'name', title: 'Name', text: (_) => 'A'),
              MzColumn(id: 'actions', title: '', text: (_) => 'Open'),
            ],
          ),
        );
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        expect(
          [
            for (final node
                in find.semantics
                    .byPredicate(
                      (node) =>
                          node.getSemanticsData().role ==
                          SemanticsRole.columnHeader,
                    )
                    .evaluate())
              node.label,
          ],
          ['Move row', 'Name', 'Untitled column'],
        );
      } finally {
        handle.dispose();
      }
    });
  });

  group('Inline-closure {Object? identity} stability & 5,000-row virtualized '
      'scroll stress', () {
    testWidgets('inline-closure {Object? identity} prevents spurious resolve '
        'calls across 10 parent rebuilds on MzTable, and updates on change', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        var calls = 0;
        var identity = 'orders-v1';
        var tick = 0;
        late StateSetter setHostState;
        final columns = [
          MzColumn(
            id: 'id',
            title: 'ID',
            width: const MzColumnWidth.fixed(100),
            text: (row) => 'R$row',
          ),
          MzColumn(
            id: 'name',
            title: 'Name',
            width: const MzColumnWidth.fixed(140),
            text: (row) => 'Item $row',
          ),
        ];
        final delegate = MzTableBuilderDelegate(
          rowCount: 4,
          rowKey: (i) => 'k$i',
        );
        final tableWidget = MzTable(
          delegate: delegate,
          columns: columns,
          itemExtent: 40,
        );

        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return Column(
                children: [
                  Text('Tick $tick'),
                  Expanded(
                    child: MzTableSemantics(
                      scopeId: 'orders',
                      resolver: MzTableSemanticsResolver.identifiers((target) {
                        calls++;
                        return switch (target) {
                          MzTableRootTarget(:final scopeId) =>
                            '$identity.$scopeId.root',
                          MzTableHeaderCellTarget(:final columnId) =>
                            '$identity.hdr.$columnId',
                          MzTableRowTarget(:final rowIndex) =>
                            '$identity.row.$rowIndex',
                          MzTableCellTarget(:final rowIndex, :final columnId) =>
                            '$identity.cell.$rowIndex.$columnId',
                          _ => null,
                        };
                      }, identity: identity),
                      child: tableWidget,
                    ),
                  ),
                ],
              );
            },
          ),
        );

        final initialCalls = calls;
        expect(initialCalls, greaterThan(0));
        expect(_nodesById(tester, 'orders-v1.orders.root'), hasLength(1));
        expect(_nodesById(tester, 'orders-v1.hdr.id'), hasLength(1));
        expect(_nodesById(tester, 'orders-v1.cell.0.name'), hasLength(1));

        // Rebuild parent 10x with fresh inline closures + SAME identity.
        for (var i = 1; i <= 10; i++) {
          setHostState(() => tick = i);
          await tester.pump();
        }
        expect(
          calls,
          initialCalls,
          reason: 'Same identity must trigger 0 extra resolve() calls',
        );

        // Change identity -> immediate update across root, header, row & cell.
        setHostState(() => identity = 'orders-v2');
        await tester.pump();
        expect(calls, greaterThan(initialCalls));
        expect(_nodesById(tester, 'orders-v2.orders.root'), hasLength(1));
        expect(_nodesById(tester, 'orders-v2.hdr.id'), hasLength(1));
        expect(_nodesById(tester, 'orders-v2.cell.0.name'), hasLength(1));
        expect(_nodesById(tester, 'orders-v1.orders.root'), isEmpty);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('5,000-row grouped table with left + right pinned columns and '
        'sticky headers stays free of duplicate or stale identifiers across '
        'vertical & horizontal scrolling', (tester) async {
      final handle = tester.ensureSemantics();
      final vController = ScrollController();
      final hController = ScrollController();
      addTearDown(() {
        vController.dispose();
        hController.dispose();
      });
      try {
        final delegate = _LargeGroupedDelegate();
        const rowExtent = 40.0;
        final columns = <MzColumnNode>[
          MzColumn(
            id: 'id',
            title: 'ID',
            pin: MzColumnPin.leading,
            width: const MzColumnWidth.fixed(90),
            text: (r) => 'ID-$r',
          ),
          for (var c = 0; c < 8; c++)
            MzColumn(
              id: 'c$c',
              title: 'Col $c',
              width: const MzColumnWidth.fixed(120),
              text: (r) => 'V-$r-$c',
            ),
          MzColumn(
            id: 'actions',
            title: 'Actions',
            pin: MzColumnPin.trailing,
            width: const MzColumnWidth.fixed(90),
            text: (r) => 'Act-$r',
          ),
        ];

        await pumpApp(
          tester,
          SizedBox(
            width: 600,
            height: 440,
            child: MzTableSemantics(
              scopeId: 'grid5k',
              resolver: MzTableSemanticsResolver.identifiers(
                (target) => switch (target) {
                  MzTableRootTarget(:final scopeId) => '$scopeId.root',
                  MzTableHeaderRowTarget(:final scopeId) => '$scopeId.hdr.row',
                  MzTableHeaderCellTarget(:final scopeId, :final columnId) =>
                    '$scopeId.hdr.$columnId',
                  MzTableRowTarget(
                    :final scopeId,
                    :final kind,
                    :final rowIndex,
                    :final rowKey,
                  ) =>
                    '$scopeId.row.${kind.name}.$rowIndex.$rowKey',
                  MzTableCellTarget(
                    :final scopeId,
                    :final rowIndex,
                    :final rowKey,
                    :final columnId,
                  ) =>
                    '$scopeId.cell.$rowIndex.$rowKey.$columnId',
                  _ => null,
                },
                identity: 'grid5k',
              ),
              child: MzTable(
                delegate: delegate,
                columns: columns,
                itemExtent: rowExtent,
                header: const MzTableHeader(height: 40),
                grouping: const MzTableGrouping(),
                verticalDetails: ScrollableDetails.vertical(
                  controller: vController,
                ),
                horizontalDetails: ScrollableDetails.horizontal(
                  controller: hController,
                ),
              ),
            ),
          ),
        );

        SemanticsNode? findNodeWithAction(SemanticsAction action) {
          final root = tester
              .binding
              .renderViews
              .single
              .owner!
              .semanticsOwner!
              .rootSemanticsNode!;
          SemanticsNode? found;
          void walk(SemanticsNode node) {
            if (found != null) return;
            if (node.getSemanticsData().hasAction(action)) {
              found = node;
              return;
            }
            node.visitChildren((child) {
              walk(child);
              return found == null;
            });
          }

          walk(root);
          return found;
        }

        void assertCleanTableTree({
          required int expectedDataRow,
          required String expectedMiddleCol,
        }) {
          final root = tester
              .binding
              .renderViews
              .single
              .owner!
              .semanticsOwner!
              .rootSemanticsNode!;
          final ids = <String>[];
          final nodesById = <String, SemanticsNode>{};
          void walk(SemanticsNode node) {
            final id = node.identifier;
            if (id.isNotEmpty) {
              ids.add(id);
              nodesById[id] = node;
            }
            node.visitChildren((child) {
              walk(child);
              return true;
            });
          }

          walk(root);
          final unique = ids.toSet();
          final dups = ids
              .where((id) => ids.indexOf(id) != ids.lastIndexOf(id))
              .toSet();
          expect(
            ids.length,
            unique.length,
            reason:
                'Duplicate identifiers at row $expectedDataRow / '
                '$expectedMiddleCol: $dups',
          );
          // Sticky header & pinned header cells always present.
          expect(unique, contains('grid5k.root'));
          expect(unique, contains('grid5k.hdr.row'));
          expect(unique, contains('grid5k.hdr.id'));
          expect(unique, contains('grid5k.hdr.actions'));
          expect(unique, contains('grid5k.hdr.$expectedMiddleCol'));

          // Visible data row has distinct left-pinned, middle-scrollable, and
          // right-pinned cells properly anchored horizontally.
          final leftId = 'grid5k.cell.$expectedDataRow.r-$expectedDataRow.id';
          final midId =
              'grid5k.cell.$expectedDataRow.r-$expectedDataRow.'
              '$expectedMiddleCol';
          final rightId =
              'grid5k.cell.$expectedDataRow.r-$expectedDataRow.actions';
          expect(unique, contains(leftId));
          expect(unique, contains(midId));
          expect(unique, contains(rightId));

          final leftRect = nodesById[leftId]!.rect;
          final midRect = nodesById[midId]!.rect;
          final rightRect = nodesById[rightId]!.rect;
          expect(leftRect.left, lessThan(midRect.left));
          expect(midRect.left, lessThan(rightRect.left));
          expect(rightRect.right, closeTo(600, 1.0));
          expect(leftRect.left, closeTo(0, 1.0));

          // Zero stale recycled row/cell identifiers: every data row or cell
          // node has matching index & rowKey, and lies near the active
          // viewport (ignoring the single currently pinned group header).
          for (final id in unique) {
            if (id.startsWith('grid5k.row.data.')) {
              final parts = id.split('.');
              final rowIdx = int.parse(parts[3]);
              final rowKey = parts[4];
              expect(rowKey, 'r-$rowIdx');
              expect(
                (rowIdx - expectedDataRow).abs(),
                lessThan(80),
                reason:
                    'Stale off-screen data row $id at visible row '
                    '$expectedDataRow',
              );
            } else if (id.startsWith('grid5k.cell.')) {
              final parts = id.split('.');
              final rowIdx = int.parse(parts[2]);
              final rowKey = parts[3];
              if (rowKey.startsWith('r-')) {
                expect(rowKey, 'r-$rowIdx');
                expect(
                  (rowIdx - expectedDataRow).abs(),
                  lessThan(80),
                  reason:
                      'Stale off-screen cell $id at visible row '
                      '$expectedDataRow',
                );
              }
            }
          }
        }

        // 1. Initial top-left (row 0 is group header g-0, row 1 is data r-1).
        assertCleanTableTree(expectedDataRow: 1, expectedMiddleCol: 'c0');

        // 2. Drive SemanticsAction.scrollUp (scroll down vertically) and
        // SemanticsAction.scrollDown (back up).
        final owner = tester.binding.renderViews.single.owner!.semanticsOwner!;
        final vUpNode = findNodeWithAction(SemanticsAction.scrollUp)!;
        owner.performAction(vUpNode.id, SemanticsAction.scrollUp);
        await tester.pumpAndSettle();
        expect(vController.offset, greaterThan(0));
        final afterVUp = ((vController.offset / rowExtent).floor() + 2).clamp(
          1,
          delegate.rowCount - 1,
        );
        final vUpDataRow = delegate.rowKindAt(afterVUp) == MzTableRowKind.row
            ? afterVUp
            : afterVUp + 1;
        assertCleanTableTree(
          expectedDataRow: vUpDataRow,
          expectedMiddleCol: 'c0',
        );

        final vDownNode = findNodeWithAction(SemanticsAction.scrollDown)!;
        owner.performAction(vDownNode.id, SemanticsAction.scrollDown);
        await tester.pumpAndSettle();
        assertCleanTableTree(expectedDataRow: 1, expectedMiddleCol: 'c0');

        // 3. Drive SemanticsAction.scrollLeft (scroll right horizontally) and
        // SemanticsAction.scrollRight (back left).
        final hLeftNode = findNodeWithAction(SemanticsAction.scrollLeft)!;
        owner.performAction(hLeftNode.id, SemanticsAction.scrollLeft);
        await tester.pumpAndSettle();
        expect(hController.offset, greaterThan(0));
        final visibleColAfterHLeft = ((hController.offset + 120) / 120)
            .floor()
            .clamp(0, 7);
        assertCleanTableTree(
          expectedDataRow: 1,
          expectedMiddleCol: 'c$visibleColAfterHLeft',
        );

        final hRightNode = findNodeWithAction(SemanticsAction.scrollRight)!;
        owner.performAction(hRightNode.id, SemanticsAction.scrollRight);
        await tester.pumpAndSettle();
        assertCleanTableTree(expectedDataRow: 1, expectedMiddleCol: 'c0');

        // 4. Deep programmatic jumps across 5,000+ rows & far-right columns.
        // Jump to middle (~row 2,550) + far right (c7).
        vController.jumpTo(2550 * rowExtent);
        hController.jumpTo(hController.position.maxScrollExtent);
        await tester.pump();
        final midDataRow = delegate.rowKindAt(2552) == MzTableRowKind.row
            ? 2552
            : 2553;
        assertCleanTableTree(
          expectedDataRow: midDataRow,
          expectedMiddleCol: 'c7',
        );

        // Jump near end (~row 5,020 of 5,050 rows) + middle column.
        vController.jumpTo(5020 * rowExtent);
        hController.jumpTo(360);
        await tester.pump();
        final endDataRow = delegate.rowKindAt(5022) == MzTableRowKind.row
            ? 5022
            : 5023;
        assertCleanTableTree(
          expectedDataRow: endDataRow,
          expectedMiddleCol: 'c4',
        );

        // Jump back to origin (0, 0).
        vController.jumpTo(0);
        hController.jumpTo(0);
        await tester.pump();
        assertCleanTableTree(expectedDataRow: 1, expectedMiddleCol: 'c0');
      } finally {
        handle.dispose();
      }
    });

    testWidgets(
      'small-delta (40px) vertical and horizontal scroll updates row and cell '
      'SemanticsNode global rects with zero collisions',
      (tester) async {
        Rect globalSemanticsRect(SemanticsNode node) {
          var rect = node.rect;
          for (SemanticsNode? cur = node; cur != null; cur = cur.parent) {
            final t = cur.transform;
            if (t != null) {
              rect = MatrixUtils.transformRect(t, rect);
            }
          }
          final dpr = tester.view.devicePixelRatio;
          return Rect.fromLTRB(
            rect.left / dpr,
            rect.top / dpr,
            rect.right / dpr,
            rect.bottom / dpr,
          );
        }

        Map<String, Rect> collectByPrefix(String prefix) {
          final root = tester
              .binding
              .renderViews
              .single
              .owner!
              .semanticsOwner!
              .rootSemanticsNode!;
          final rects = <String, Rect>{};
          void walk(SemanticsNode node) {
            if (!node.isMergedIntoParent &&
                !node.flagsCollection.isHidden &&
                node.identifier.startsWith(prefix)) {
              final r = globalSemanticsRect(node);
              if (!r.isEmpty) {
                rects[node.identifier] = r;
              }
            }
            node.visitChildren((child) {
              walk(child);
              return true;
            });
          }

          walk(root);
          return rects;
        }

        void assertNoCollisions(Map<String, Rect> rects, String label) {
          final entries = rects.entries.toList();
          for (var i = 0; i < entries.length; i++) {
            for (var j = i + 1; j < entries.length; j++) {
              final inter = entries[i].value.intersect(entries[j].value);
              expect(
                inter.width > 0.5 && inter.height > 0.5,
                isFalse,
                reason:
                    '$label: ${entries[i].key} (${entries[i].value}) overlaps '
                    '${entries[j].key} (${entries[j].value})',
              );
            }
          }
        }

        final vController = ScrollController();
        final hController = ScrollController();
        addTearDown(vController.dispose);
        addTearDown(hController.dispose);

        final columns = <MzColumnNode>[
          for (var c = 0; c < 8; c++)
            MzColumn(
              id: 'c$c',
              title: 'Col $c',
              width: const MzColumnWidth.fixed(120),
              text: c.isEven ? (r) => 'R${r}C$c' : null,
              cellBuilder: c.isOdd
                  ? (context, v) => Semantics(
                      container: true,
                      identifier: 'wcell.${v.row}.c$c',
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text('W${v.row}C$c'),
                      ),
                    )
                  : null,
            ),
        ];

        final handle = tester.ensureSemantics();
        try {
          await pumpApp(
            tester,
            SizedBox(
              width: 480,
              height: 400,
              child: MzTableSemantics(
                scopeId: 'tbl',
                resolver: const MzTableSemanticsResolver.identifiers(
                  _allTargetId,
                  identity: 'small-scroll',
                ),
                child: MzTable(
                  delegate: const _PlainRowsDelegate(40),
                  columns: columns,
                  itemExtent: 80,
                  header: const MzTableHeader(height: 40),
                  verticalDetails: ScrollableDetails.vertical(
                    controller: vController,
                  ),
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: hController,
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          // 1. Vertical 40px steps (0 -> 40 -> 80).
          var prevRows = collectByPrefix('tbl.row.data.');
          var prevCells = collectByPrefix('tbl.cell.');
          expect(prevRows, isNotEmpty);
          expect(prevCells, isNotEmpty);
          assertNoCollisions(prevRows, 'initial rows');
          assertNoCollisions(prevCells, 'initial cells');

          for (final step in const [40.0, 80.0]) {
            vController.jumpTo(step);
            await tester.pump();

            final nextRows = collectByPrefix('tbl.row.data.');
            final nextCells = collectByPrefix('tbl.cell.');
            assertNoCollisions(nextRows, 'v=$step rows');
            assertNoCollisions(nextCells, 'v=$step cells');

            var checkedRows = 0;
            for (final e in nextRows.entries) {
              final prev = prevRows[e.key];
              if (prev == null) continue;
              if (prev.top < 100 || prev.bottom > 390 || e.value.top < 60) {
                continue;
              }
              checkedRows++;
              expect(
                e.value.top,
                closeTo(prev.top - 40.0, 0.01),
                reason: 'v=$step ${e.key} top shifted -40',
              );
            }
            expect(checkedRows, greaterThan(0), reason: 'v=$step rows checked');

            var checkedCells = 0;
            for (final e in nextCells.entries) {
              final prev = prevCells[e.key];
              if (prev == null) continue;
              if (prev.top < 100 || prev.bottom > 390 || e.value.top < 60) {
                continue;
              }
              checkedCells++;
              expect(
                e.value.top,
                closeTo(prev.top - 40.0, 0.01),
                reason: 'v=$step ${e.key} top shifted -40',
              );
            }
            expect(
              checkedCells,
              greaterThan(0),
              reason: 'v=$step cells checked',
            );

            prevRows = nextRows;
            prevCells = nextCells;
          }

          // 2. Horizontal 40px steps (0 -> 40 -> 80).
          var prevHCells = collectByPrefix('tbl.cell.');
          var prevWCells = collectByPrefix('wcell.');
          for (final step in const [40.0, 80.0]) {
            hController.jumpTo(step);
            await tester.pump();

            final nextHCells = collectByPrefix('tbl.cell.');
            final nextWCells = collectByPrefix('wcell.');
            assertNoCollisions(nextHCells, 'h=$step cells');
            assertNoCollisions(nextWCells, 'h=$step widget cells');

            var checkedCells = 0;
            for (final e in nextHCells.entries) {
              final prev = prevHCells[e.key];
              if (prev == null) continue;
              if (prev.left < 40 || prev.right > 440) continue;
              checkedCells++;
              expect(
                e.value.left,
                closeTo(prev.left - 40.0, 0.01),
                reason: 'h=$step ${e.key} left shifted -40',
              );
            }
            expect(
              checkedCells,
              greaterThan(0),
              reason: 'h=$step cells checked',
            );

            var checkedWCells = 0;
            for (final e in nextWCells.entries) {
              final prev = prevWCells[e.key];
              if (prev == null) continue;
              if (prev.left < 40 || prev.right > 440) continue;
              checkedWCells++;
              expect(
                e.value.left,
                closeTo(prev.left - 40.0, 0.01),
                reason: 'h=$step ${e.key} widget left shifted -40',
              );
            }
            expect(
              checkedWCells,
              greaterThan(0),
              reason: 'h=$step widget cells checked',
            );

            prevHCells = nextHCells;
            prevWCells = nextWCells;
          }
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets('grouped sticky-header and sticky-footer table '
        'excludes occluded data rows from semantics while keeping visible rows '
        'and scroll actions intact', (tester) async {
      Rect globalSemanticsRect(SemanticsNode node) {
        var rect = node.rect;
        for (SemanticsNode? cur = node; cur != null; cur = cur.parent) {
          final t = cur.transform;
          if (t != null) {
            rect = MatrixUtils.transformRect(t, rect);
          }
        }
        final dpr = tester.view.devicePixelRatio;
        return Rect.fromLTRB(
          rect.left / dpr,
          rect.top / dpr,
          rect.right / dpr,
          rect.bottom / dpr,
        );
      }

      final vController = ScrollController();
      addTearDown(vController.dispose);
      final columns = <MzColumnNode>[
        MzColumn(
          id: 'id',
          title: 'ID',
          width: const MzColumnWidth.fixed(160),
          text: (r) => 'ID-$r',
        ),
        MzColumn(
          id: 'name',
          title: 'Name',
          width: const MzColumnWidth.fixed(240),
          text: (r) => 'Row $r',
        ),
      ];

      final handle = tester.ensureSemantics();
      try {
        await pumpApp(
          tester,
          SizedBox(
            width: 440,
            height: 440,
            child: MzTableSemantics(
              scopeId: 'occ',
              resolver: const MzTableSemanticsResolver.identifiers(
                _allTargetId,
                identity: 'occlusion',
              ),
              child: MzTable(
                delegate: _LargeGroupedDelegate(),
                columns: columns,
                itemExtent: 40,
                header: const MzTableHeader(height: 44),
                grouping: const MzTableGrouping(),
                footer: const MzTableFooter.totals(
                  totals: {'id': 'Summary Footer', 'name': '5,000'},
                  height: 40,
                ),
                verticalDetails: ScrollableDetails.vertical(
                  controller: vController,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Scroll down across multiple rows within Group 0 (and again deep
        // into Group 2) so several data rows sit directly underneath the
        // sticky table header + sticky group header AND underneath the
        // sticky footer.
        for (final offset in const [120.0, 260.0, 8220.0]) {
          vController.jumpTo(offset);
          await tester.pump();

          final root = tester
              .binding
              .renderViews
              .single
              .owner!
              .semanticsOwner!
              .rootSemanticsNode!;
          Rect? headerRect;
          final groupRects = <Rect>[];
          final visibleDataRows = <String, Rect>{};
          Rect? footerRect;

          void walk(SemanticsNode node) {
            if (!node.isMergedIntoParent && !node.flagsCollection.isHidden) {
              final id = node.identifier;
              final r = globalSemanticsRect(node);
              if (!r.isEmpty) {
                if (id == 'occ.header.row') {
                  headerRect = r;
                } else if (id.startsWith('occ.row.group.')) {
                  groupRects.add(r);
                } else if (id.startsWith('occ.row.data.')) {
                  visibleDataRows[id] = r;
                } else if (id.startsWith('occ.row.footer.')) {
                  footerRect = r;
                }
              }
            }
            node.visitChildren((child) {
              walk(child);
              return true;
            });
          }

          walk(root);

          expect(headerRect, isNotNull, reason: 'offset=$offset header');
          expect(groupRects, isNotEmpty, reason: 'offset=$offset group');
          expect(footerRect, isNotNull, reason: 'offset=$offset footer');
          expect(
            visibleDataRows,
            isNotEmpty,
            reason: 'offset=$offset visible data rows',
          );

          // Pinned top band ends at the bottom of the sticky group header
          // directly under the sticky table header.
          final stickyGroup = groupRects.reduce(
            (a, b) => a.top <= b.top ? a : b,
          );
          final stickyTopBottom = stickyGroup.bottom > headerRect!.bottom
              ? stickyGroup.bottom
              : headerRect!.bottom;
          final stickyFooterTop = footerRect!.top;

          // Zero non-hidden data rows may sit completely behind the sticky
          // table header + sticky group header, or behind the sticky footer.
          for (final entry in visibleDataRows.entries) {
            expect(
              entry.value.bottom,
              greaterThan(stickyTopBottom + 0.5),
              reason:
                  'offset=$offset: ${entry.key} (${entry.value}) sits '
                  'completely behind sticky headers (bottom=$stickyTopBottom)',
            );
            expect(
              entry.value.top,
              lessThan(stickyFooterTop - 0.5),
              reason:
                  'offset=$offset: ${entry.key} (${entry.value}) sits '
                  'completely behind sticky footer (top=$stickyFooterTop)',
            );
          }
        }

        // Verify SemanticsAction.scrollUp and scrollDown still work cleanly.
        final owner = tester.binding.renderViews.single.owner!.semanticsOwner!;
        SemanticsNode? findActionNode(SemanticsAction action) {
          SemanticsNode? found;
          void walk(SemanticsNode node) {
            if (node.getSemanticsData().hasAction(action)) {
              found = node;
              return;
            }
            node.visitChildren((c) {
              walk(c);
              return found == null;
            });
          }

          walk(owner.rootSemanticsNode!);
          return found;
        }

        vController.jumpTo(200);
        await tester.pump();
        owner.performAction(
          findActionNode(SemanticsAction.scrollUp)!.id,
          SemanticsAction.scrollUp,
        );
        await tester.pumpAndSettle();
        expect(vController.offset, greaterThan(200));

        final afterUp = vController.offset;
        owner.performAction(
          findActionNode(SemanticsAction.scrollDown)!.id,
          SemanticsAction.scrollDown,
        );
        await tester.pumpAndSettle();
        expect(vController.offset, lessThan(afterUp));
      } finally {
        handle.dispose();
      }
    });
  });
}

class _PlainRowsDelegate extends MzTableDelegate {
  const _PlainRowsDelegate(this.rowCount);

  @override
  final int rowCount;

  @override
  Object? rowKey(int index) => 'r-$index';
}

/// 50 groups × (1 group header + 100 data rows) = 5,050 total rows (5,000 data
/// rows + 50 sticky group headers).
class _LargeGroupedDelegate extends MzTableDelegate {
  static const int _groupStride = 101;
  static const int _groupCount = 50;

  @override
  int get rowCount => _groupCount * _groupStride;

  @override
  Object? rowKey(int index) =>
      index % _groupStride == 0 ? 'g-${index ~/ _groupStride}' : 'r-$index';

  @override
  MzTableRowKind rowKindAt(int index) => index % _groupStride == 0
      ? const MzTableRowKind.group(level: 0)
      : MzTableRowKind.row;

  @override
  MzTableGroup? groupAt(int index) {
    if (index % _groupStride != 0) return null;
    final g = index ~/ _groupStride;
    return MzTableGroup(
      key: 'g-$g',
      columnId: 'id',
      value: 'Group $g',
      depth: 0,
      count: 100,
      collapsed: false,
    );
  }

  @override
  int? groupRowOf(int index) =>
      index % _groupStride == 0 ? null : (index ~/ _groupStride) * _groupStride;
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
