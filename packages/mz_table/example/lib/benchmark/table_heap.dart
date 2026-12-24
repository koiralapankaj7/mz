import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzSliver;
import 'package:mz_table/extension.dart' show MzTextCache;
import 'package:mz_table/mz_table.dart';

/// Profiles cycled across `mz_table` heap-soak iterations.
enum TableHeapProfile {
  /// 100k rows x 60 cols, leading + trailing pins, cell range + cursor.
  paintedWide,

  /// 100k rows, leading & trailing scroll areas + pin budget + minimized strip.
  scrollAreas,

  /// 100k rows, 2-level sticky groups + MzGroupDecoration + footer.
  groupedDecorated,

  /// 100k rows, MzTableEditing open/cancel + MzTableFiltering + MzCellMarks.
  editingFiltering,

  /// 100k rows, widget cells + MzMergedCells + MzRowSwiping + details + bands.
  widgetAndMerged,
}

/// Full-lifecycle Chrome heap soak for `mz_table` with bounded, non-evicting
/// weak probes and touched-buffer control calibration.
final class TableHeapFixture {
  /// Uses a real mounted host and completed-frame barrier.
  TableHeapFixture({
    required this.present,
    required this.frame,
    this.probeLimit = 16000,
  }) {
    if (probeLimit < 1) throw RangeError.value(probeLimit);
  }

  /// Mounts/unmounts the table workload.
  final Future<void> Function(Widget) present;

  /// Actual completed-frame barrier.
  final Future<void> Function() frame;

  /// Maximum weak entries per family; live entries are never evicted.
  final int probeLimit;

  /// All required raw survivor fields (11 families), including explicit zeroes.
  static const probeFamilies = [
    'controller',
    'delegate',
    'columns',
    'payload',
    'buffer',
    'state',
    'element',
    'render',
    'row_render',
    'text_cache',
    'control',
  ];

  static const int _rowCount = 100000;
  static const int _columnCount = 60;
  static const double _rowHeight = 32;

  final _probes = <String, List<WeakReference<Object>>>{
    for (final family in probeFamilies) family: [],
  };
  final _registrations = <String, int>{
    for (final family in probeFamilies) family: 0,
  };

  MzTableController? _held;
  List<Uint8List> _controls = [];
  bool _closed = false;
  bool _busy = false;
  int _cycles = 0;
  int _lastScrollPositions = 0;

  void _probe(String family, Object value) {
    final probes = _probes[family]!
      ..removeWhere((probe) => probe.target == null);
    if (probes.length >= probeLimit) {
      throw StateError('Live weak-probe capacity exceeded: $family');
    }
    probes.add(WeakReference(value));
    _registrations[family] = _registrations[family]! + 1;
  }

  static const List<TableHeapProfile> _profiles = TableHeapProfile.values;

  Future<void> _cycle() async {
    final profile = _profiles[_cycles % _profiles.length];
    final payload = _Payload(Uint8List(65536)..fillRange(0, 65536, 7));
    final controller = MzTableController();
    final vertical = ScrollController();
    final horizontal = ScrollController();
    final tableKey = GlobalKey();
    final marks = profile == TableHeapProfile.editingFiltering
        ? _HeapMarks()
        : null;
    final columns = _buildColumns(profile, payload);
    final delegate = _buildDelegate(profile, _rowCount, payload);
    var sortAscending = true;
    var filterInputs = const <Object, MzColumnFilterInput>{};
    var activeColumns = columns;

    Widget buildHost() => MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SizedBox(
          width: 1280,
          height: 720,
          child: _buildTable(
            key: tableKey,
            profile: profile,
            delegate: delegate,
            columns: activeColumns,
            controller: controller,
            vertical: vertical,
            horizontal: horizontal,
            marks: marks,
            sortAscending: sortAscending,
            filterInputs: filterInputs,
            onFilterChanged: (change) {
              filterInputs = change.applyTo(filterInputs);
            },
          ),
        ),
      ),
    );

    try {
      await present(buildHost());
      await frame();

      // Frame 1: vertical scroll.
      if (vertical.hasClients && vertical.position.maxScrollExtent > 0) {
        vertical.jumpTo(
          (vertical.position.maxScrollExtent < 480)
              ? vertical.position.maxScrollExtent
              : 480,
        );
      }
      await frame();

      // Frame 2: horizontal scroll.
      if (horizontal.hasClients && horizontal.position.maxScrollExtent > 0) {
        horizontal.jumpTo(
          (horizontal.position.maxScrollExtent < 320)
              ? horizontal.position.maxScrollExtent
              : 320,
        );
      }
      await frame();

      // Frame 3: cell cursor + range selection.
      final targetRow = _firstDataRow(delegate, 18);
      controller.cursor.value = MzCellPosition(
        row: targetRow,
        rowKey: delegate.rowKey(targetRow),
        column: 3,
        byKeyboard: true,
      );
      controller.range.setRange(MzCellRange(targetRow, 2, targetRow + 4, 6));
      await frame();

      // Frame 4: edit open + cancel (or range expansion on non-edit profiles).
      if (profile == TableHeapProfile.editingFiltering) {
        controller.cursor.value = MzCellPosition(
          row: targetRow,
          rowKey: delegate.rowKey(targetRow),
          column: 3,
          active: true,
        );
        await frame();
        controller.endEdit(cancel: true);
        marks?.triggerFlash(targetRow);
      } else {
        controller.range.setRange(MzCellRange(targetRow, 1, targetRow + 6, 8));
        await frame();
      }

      // Frame 5: column resize/minimize or filter/sort rebuild.
      sortAscending = !sortAscending;
      if (profile == TableHeapProfile.editingFiltering) {
        filterInputs = const {3: MzColumnFilterInput(columnId: 3, text: 'R-')};
      } else if (profile == TableHeapProfile.scrollAreas) {
        activeColumns = [
          for (var i = 0; i < columns.length; i++)
            if (i == 2 && columns[i] is MzColumn)
              (columns[i] as MzColumn).copyWith(minimized: true)
            else
              columns[i],
        ];
      } else if (profile == TableHeapProfile.paintedWide &&
          columns[3] is MzColumn) {
        activeColumns = [
          for (var i = 0; i < columns.length; i++)
            if (i == 3)
              (columns[i] as MzColumn).copyWith(
                width: const MzColumnWidth.resizable(168),
              )
            else
              columns[i],
        ];
      }
      await present(buildHost());

      // Frame 6: second vertical scroll step & capture live probes.
      if (vertical.hasClients && vertical.position.maxScrollExtent > 0) {
        final next = vertical.position.pixels + 240;
        vertical.jumpTo(
          next > vertical.position.maxScrollExtent
              ? vertical.position.maxScrollExtent
              : next,
        );
      }
      await frame();

      final handles = _captureHandles(tableKey.currentContext! as Element);
      _probe('controller', controller);
      _probe('delegate', delegate);
      _probe('columns', columns);
      _probe('payload', payload);
      // Distinct object proves captured-payload ownership & backing memory.
      _probe('buffer', payload.buffer);
      _probe('state', handles.state);
      _probe('element', handles.element);
      _probe('render', handles.render);
      _probe('row_render', handles.rowRender);
      _probe('text_cache', handles.textCache);

      // Clear focus and unmount cleanly so no stray DOM inputs linger.
      FocusManager.instance.primaryFocus?.unfocus();
      await present(const SizedBox.shrink());
      await frame();
    } finally {
      _lastScrollPositions =
          vertical.positions.length + horizontal.positions.length;
      marks?.dispose();
      vertical.dispose();
      horizontal.dispose();
      controller.dispose();
      // Deliberately hold one disposed controller root to verify closed-owner
      // disposal releases delegates, columns, rows, and text caches.
      _held = controller;
    }

    if (_cycles % 4 == 3) {
      await _exerciseFeatureTeardown(payload);
    }
  }

  /// Exercises 10,000 -> 10 -> 0 row shrink teardown with group decorations,
  /// cell marks, cell selection, column resizing, minimized strip, and
  /// horizontal scroll areas so any retained buffers/layers/delegates pin
  /// [payload] and surface in Chrome heap-soak checks.
  Future<void> _exerciseFeatureTeardown(_Payload payload) async {
    final controller = MzTableController();
    final vertical = ScrollController();
    final horizontal = ScrollController();
    final marks = _HeapMarks();
    final columns = _buildShrinkColumns(payload);

    Widget buildTable(int count) => MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SizedBox(
          width: 1280,
          height: 720,
          child: MzTable(
            delegate: _groupedDelegate(count, payload),
            columns: columns,
            controller: controller,
            itemExtent: _rowHeight,
            verticalDetails: ScrollableDetails.vertical(controller: vertical),
            horizontalDetails: ScrollableDetails.horizontal(
              controller: horizontal,
            ),
            grouping: MzTableGrouping(
              decoration: (group) => MzGroupDecoration.card(
                color: const Color(0xFFF6F7F9),
                side: const BorderSide(color: Color(0xFFD0D5DD)),
              ),
            ),
            cellMarks: marks,
            selection: const MzTableSelection.cells(columns: true),
            navigation: const MzTableNavigation.cells(),
            columnResizing: MzColumnResizing(onResize: (_) {}),
            pinning: const MzTablePinning(
              leadingExtent: MzPinExtent.pixels(220),
              trailingExtent: MzPinExtent.pixels(180),
              budget: MzPinBudget(
                minBody: MzPinExtent.pixels(240),
                minimizeFirst: true,
              ),
            ),
          ),
        ),
      ),
    );

    try {
      await present(buildTable(10000));
      await frame();
      if (vertical.hasClients && vertical.position.maxScrollExtent > 0) {
        vertical.jumpTo(1200);
      }
      if (horizontal.hasClients && horizontal.position.maxScrollExtent > 0) {
        horizontal.jumpTo(400);
      }
      controller.cursor.value = const MzCellPosition(
        row: 40,
        rowKey: 40,
        column: 5,
      );
      controller.range.setRange(const MzCellRange(40, 2, 44, 8));
      marks.triggerFlash(40);
      await frame();

      await present(buildTable(10));
      await frame();

      await present(buildTable(0));
      await frame();

      FocusManager.instance.primaryFocus?.unfocus();
      await present(const SizedBox.shrink());
      await frame();
    } finally {
      marks.dispose();
      vertical.dispose();
      horizontal.dispose();
      controller.dispose();
    }
  }

  /// Mounts, exercises 6 frames, unmounts and disposes every owner per cycle.
  Future<Map<String, Object?>> run(int cycles) async {
    if (_busy || _closed) throw StateError('Lifecycle fixture closed or busy');
    if (cycles < 1 || cycles > 1000) throw RangeError.range(cycles, 1, 1000);
    _busy = true;
    try {
      for (var i = 0; i < cycles; i++) {
        await _cycle();
        _cycles++;
      }
      return {
        'workload': 'mz-table',
        'completed_cycles': _cycles,
        'row_count': _rowCount,
        'mounts': _cycles,
        'unmounts': _cycles,
        'disposals': _cycles,
        'update_frames': _cycles * 6,
        'retained_fixture_roots': _held == null ? 0 : 1,
        'held_closed_owners': _held == null ? 0 : 1,
        'held_closed_controllers': _held == null ? 0 : 1,
        'controller_disposed': _held != null,
        'controller_attached': _held?.hasClients ?? false,
        'held_delegates': 0,
        'held_columns': 0,
        'scroll_positions': _lastScrollPositions,
        'remaining_operations': 0,
        'probe_registrations': Map<String, int>.of(_registrations),
      };
    } finally {
      _busy = false;
    }
  }

  /// Raw survivors; exactly one closed controller is intentionally retained.
  Map<String, Object?> readProbes() => {
    for (final family in probeFamilies)
      family: _probes[family]!.where((probe) => probe.target != null).length,
    'probe_registrations': Map<String, int>.of(_registrations),
    'probe_storage': {
      for (final family in probeFamilies) family: _probes[family]!.length,
    },
    'probe_storage_limit': probeLimit,
    'retained_control_count': _controls.length,
    'retained_control_bytes': _controls.fold<int>(
      0,
      (sum, buffer) => sum + buffer.length,
    ),
    'retained_control_checksum': _controls.fold<int>(
      0,
      (sum, buffer) => sum + buffer.fold<int>(0, (sum, byte) => sum + byte),
    ),
  };

  /// Holds eight fully touched 64 KiB buffers for retained-control calibration.
  Map<String, Object?> retainControls(int count) {
    if (count != 8) {
      throw RangeError.value(count, 'count', 'Expected exactly eight');
    }
    if (_controls.isNotEmpty) throw StateError('Controls already held');
    _controls = [
      for (var i = 0; i < count; i++)
        Uint8List(65536)..fillRange(0, 65536, i + 1),
    ];
    for (final buffer in _controls) {
      _probe('control', buffer);
    }
    return readProbes();
  }

  /// Releases strong control ownership without hiding raw weak survivors.
  void releaseControls() => _controls = [];

  /// Drops the intentionally retained closed owner after measurements.
  Future<Map<String, Object?>> dispose() async {
    if (_busy) throw StateError('Lifecycle fixture busy');
    _closed = true;
    _held = null;
    releaseControls();
    await present(const SizedBox.shrink());
    await frame();
    return readProbes();
  }
}

final class _Payload {
  _Payload(this.buffer);
  final Uint8List buffer;
}

final class _TableHandles {
  const _TableHandles({
    required this.state,
    required this.element,
    required this.render,
    required this.rowRender,
    required this.textCache,
  });

  final State state;
  final Element element;
  final RenderObject render;
  final RenderObject rowRender;
  final MzTextCache textCache;
}

_TableHandles _captureHandles(Element root) {
  StatefulElement? sliverElement;
  void findSliverTable(Element element) {
    if (sliverElement != null) return;
    if (element is StatefulElement && element.widget is MzSliverTable) {
      sliverElement = element;
      return;
    }
    element.visitChildren(findSliverTable);
  }

  findSliverTable(root);
  final tableEl = sliverElement;
  if (tableEl == null) {
    throw StateError('Mounted MzSliverTable element not found');
  }
  final render = tableEl.findRenderObject();
  if (render == null) {
    throw StateError('Mounted MzSliverTable render object not found');
  }

  MzTextCache? textCache;
  RenderObject? rowRender;
  void walkInside(Element element) {
    textCache ??= MzTextCache.maybeOf(element);
    if (rowRender == null && element.widget is MzSliver) {
      element.findRenderObject()?.visitChildren((child) {
        if (rowRender == null && child is RenderBox) {
          rowRender = child;
        }
      });
    }
    if (textCache != null && rowRender != null) return;
    element.visitChildren(walkInside);
  }

  walkInside(tableEl);
  if (textCache == null) {
    throw StateError('Mounted MzTextCache not found via MzTextCache.maybeOf');
  }
  if (rowRender == null) {
    throw StateError('Mounted row RenderBox not found under MzSliver');
  }
  return _TableHandles(
    state: tableEl.state,
    element: tableEl,
    render: render,
    rowRender: rowRender!,
    textCache: textCache!,
  );
}

int _firstDataRow(MzTableDelegate delegate, int start) {
  for (var i = start; i < delegate.rowCount; i++) {
    if (delegate.rowKindAt(i).isRow) return i;
  }
  return 0;
}

List<MzColumnNode> _buildColumns(TableHeapProfile profile, _Payload payload) {
  String cellText(int row, int col) {
    final tag = payload.buffer[0];
    return 'R$row-C$col-$tag';
  }

  return switch (profile) {
    TableHeapProfile.paintedWide => [
      for (var c = 0; c < TableHeapFixture._columnCount; c++)
        MzColumn(
          id: c,
          title: 'Col $c',
          width: MzColumnWidth.resizable(c % 5 == 1 ? 150 : 110),
          pin: c < 2
              ? MzColumnPin.leading
              : c >= TableHeapFixture._columnCount - 2
              ? MzColumnPin.trailing
              : MzColumnPin.none,
          text: (row) => cellText(row, c),
        ),
    ],
    TableHeapProfile.scrollAreas => [
      for (var c = 0; c < TableHeapFixture._columnCount; c++)
        MzColumn(
          id: c,
          title: 'Col $c',
          width: const MzColumnWidth.fixed(110),
          minimized: c == 1,
          actions: const {...MzColumnAction.defaults, MzColumnAction.minimize},
          pin: c < 4
              ? MzColumnPin.leadingScrollArea
              : c >= TableHeapFixture._columnCount - 4
              ? MzColumnPin.trailingScrollArea
              : MzColumnPin.none,
          text: (row) => cellText(row, c),
        ),
    ],
    TableHeapProfile.groupedDecorated => [
      for (var c = 0; c < TableHeapFixture._columnCount; c++)
        MzColumn(
          id: c,
          title: 'Col $c',
          width: const MzColumnWidth.fixed(116),
          pin: c < 2 ? MzColumnPin.leading : MzColumnPin.none,
          aggregate: c == 3 ? MzAggregate.sum : null,
          text: (row) => cellText(row, c),
        ),
    ],
    TableHeapProfile.editingFiltering => [
      for (var c = 0; c < TableHeapFixture._columnCount; c++)
        MzColumn(
          id: c,
          title: 'Col $c',
          width: const MzColumnWidth.fixed(120),
          pin: c < 2 ? MzColumnPin.leading : MzColumnPin.none,
          text: (row) => cellText(row, c),
          editor: c >= 2 && c < 8 ? _heapTextEditor : null,
        ),
    ],
    TableHeapProfile.widgetAndMerged => [
      for (var g = 0; g < 10; g++)
        MzColumnGroup(
          id: 'band-$g',
          label: 'Band $g',
          children: [
            for (var k = 0; k < 6; k++)
              () {
                final c = g * 6 + k;
                return MzColumn(
                  id: c,
                  title: 'Col $c',
                  width: const MzColumnWidth.fixed(120),
                  pin: c < 2 ? MzColumnPin.leading : MzColumnPin.none,
                  text: c % 4 != 0 ? (row) => cellText(row, c) : null,
                  drivesHeight: false,
                  cellBuilder: c % 4 == 0
                      ? (context, cell) => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              cellText(cell.row, c),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                      : null,
                );
              }(),
          ],
        ),
    ],
  };
}

List<MzColumnNode> _buildShrinkColumns(_Payload payload) => [
  for (var c = 0; c < TableHeapFixture._columnCount; c++)
    MzColumn(
      id: c,
      title: 'Shrink $c',
      width: const MzColumnWidth.resizable(112),
      minimized: c == 1,
      actions: const {...MzColumnAction.defaults, MzColumnAction.minimize},
      pin: c < 3
          ? MzColumnPin.leadingScrollArea
          : c >= TableHeapFixture._columnCount - 3
          ? MzColumnPin.trailingScrollArea
          : MzColumnPin.none,
      text: (row) => 'S$row-$c-${payload.buffer[0]}',
    ),
];

Widget _heapTextEditor(
  BuildContext context,
  MzTableVicinity cell,
  MzEditDraft draft,
) => MzCellTextEditor(cell: cell, draft: draft);

MzTableDelegate _buildDelegate(
  TableHeapProfile profile,
  int rows,
  _Payload payload,
) => switch (profile) {
  TableHeapProfile.groupedDecorated => _groupedDelegate(rows, payload),
  TableHeapProfile.widgetAndMerged => MzTableBuilderDelegate(
    rowCount: rows,
    rowKey: (index) => index,
    indexOfRowKey: (key) => key is int && key >= 0 && key < rows ? key : null,
    treeAt: (index) => MzTreeNode(
      depth: index % 4 == 0 ? 0 : 1,
      hasChildren: index % 4 == 0,
      expanded: true,
    ),
  ),
  _ => MzTableBuilderDelegate(
    rowCount: rows,
    rowKey: (index) => index,
    indexOfRowKey: (key) => key is int && key >= 0 && key < rows ? key : null,
  ),
};

MzTableDelegate _groupedDelegate(int rows, _Payload payload) {
  if (rows == 0) {
    return MzTableBuilderDelegate(
      rowCount: 0,
      rowKey: (index) => index,
      indexOfRowKey: (_) => null,
    );
  }
  const inner = 50;
  const perOuter = 20;
  const innerSpan = inner + 1;
  const outerSpan = 1 + perOuter * innerSpan;
  final outers = (rows / (inner * perOuter)).ceil();
  final total = outers * outerSpan;

  (int, int, int) place(int index) {
    final outer = index ~/ outerSpan;
    final at = index % outerSpan;
    if (at == 0) return (outer, -1, -1);
    final group = (at - 1) ~/ innerSpan;
    return (outer, group, (at - 1) % innerSpan - 1);
  }

  return MzTableBuilderDelegate(
    rowCount: total,
    rowKey: (index) => index,
    indexOfRowKey: (key) => key is int && key >= 0 && key < total ? key : null,
    groupRowOf: (index) => switch (place(index)) {
      (_, -1, _) => null,
      (final outer, _, -1) => outer * outerSpan,
      (final outer, final group, _) =>
        outer * outerSpan + 1 + group * innerSpan,
    },
    rowKindAt: (index) => switch (place(index)) {
      (_, -1, _) => const MzTableRowKind.group(level: 0),
      (_, _, -1) => const MzTableRowKind.group(level: 1),
      _ => MzTableRowKind.row,
    },
    groupAt: (index) => switch (place(index)) {
      (final outer, -1, _) => MzTableGroup(
        key: 'r$outer',
        columnId: 0,
        value: 'Region $outer (${payload.buffer[0]})',
        depth: 0,
        count: inner * perOuter,
        collapsed: false,
      ),
      (final outer, final group, -1) => MzTableGroup(
        key: 'r$outer/$group',
        columnId: 1,
        value: 'Store $group',
        depth: 1,
        count: inner,
        collapsed: false,
      ),
      _ => null,
    },
  );
}

Widget _buildTable({
  required GlobalKey key,
  required TableHeapProfile profile,
  required MzTableDelegate delegate,
  required List<MzColumnNode> columns,
  required MzTableController controller,
  required ScrollController vertical,
  required ScrollController horizontal,
  required _HeapMarks? marks,
  required bool sortAscending,
  required Map<Object, MzColumnFilterInput> filterInputs,
  required ValueChanged<MzFilterChange> onFilterChanged,
}) {
  final vDetails = ScrollableDetails.vertical(controller: vertical);
  final hDetails = ScrollableDetails.horizontal(controller: horizontal);
  return switch (profile) {
    TableHeapProfile.paintedWide => MzTable(
      key: key,
      delegate: delegate,
      columns: columns,
      controller: controller,
      itemExtent: TableHeapFixture._rowHeight,
      verticalDetails: vDetails,
      horizontalDetails: hDetails,
      navigation: const MzTableNavigation.cells(),
      selection: const MzTableSelection.cells(columns: true),
      columnResizing: MzColumnResizing(onResize: (_) {}),
    ),
    TableHeapProfile.scrollAreas => MzTable(
      key: key,
      delegate: delegate,
      columns: columns,
      controller: controller,
      itemExtent: TableHeapFixture._rowHeight,
      verticalDetails: vDetails,
      horizontalDetails: hDetails,
      navigation: const MzTableNavigation.cells(),
      selection: const MzTableSelection.cells(),
      pinning: const MzTablePinning(
        leadingExtent: MzPinExtent.pixels(220),
        trailingExtent: MzPinExtent.pixels(180),
        budget: MzPinBudget(
          minBody: MzPinExtent.pixels(260),
          minimizeFirst: true,
        ),
      ),
    ),
    TableHeapProfile.groupedDecorated => MzTable(
      key: key,
      delegate: delegate,
      columns: columns,
      controller: controller,
      itemExtent: TableHeapFixture._rowHeight,
      verticalDetails: vDetails,
      horizontalDetails: hDetails,
      navigation: const MzTableNavigation.cells(),
      selection: const MzTableSelection.cells(),
      grouping: MzTableGrouping(
        decoration: (group) => MzGroupDecoration.card(
          color: const Color(0xFFF6F7F9),
          side: const BorderSide(color: Color(0xFFD0D5DD)),
        ),
      ),
      footer: const MzTableFooter.totals(
        totals: {3: 100000},
        label: 'Total',
        labelColumn: 0,
      ),
    ),
    TableHeapProfile.editingFiltering => MzTable(
      key: key,
      delegate: delegate,
      columns: columns,
      controller: controller,
      itemExtent: TableHeapFixture._rowHeight,
      verticalDetails: vDetails,
      horizontalDetails: hDetails,
      navigation: const MzTableNavigation.cells(),
      selection: const MzTableSelection.cells(),
      editing: MzTableEditing(
        onEdit: (_) {},
        validate: (row, col, value) =>
            '${value ?? ''}'.isEmpty ? 'Required' : null,
      ),
      filtering: MzTableFiltering(
        inputs: filterInputs,
        onChanged: onFilterChanged,
      ),
      sorting: MzTableSorting(
        sortKeys: [
          MzSortKey(
            0,
            sortAscending ? MzSortOrder.ascending : MzSortOrder.descending,
          ),
        ],
        onSort: (_) {},
      ),
      cellMarks: marks,
    ),
    TableHeapProfile.widgetAndMerged => MzTable(
      key: key,
      delegate: delegate,
      columns: columns,
      controller: controller,
      verticalDetails: vDetails,
      horizontalDetails: hDetails,
      navigation: const MzTableNavigation.cells(),
      selection: const MzTableSelection.cells(),
      mergedCells: MzMergedCells(
        columnSpan: (row, col) => col.id == 3 && row.isEven ? 2 : 1,
        mergesDown: (row, col) => col.id == 2 && row % 3 == 0,
      ),
      rowSwiping: MzRowSwiping(
        start: [MzSwipeAction(label: 'Flag', onPressed: (_) {})],
        end: [
          MzSwipeAction(label: 'Delete', destructive: true, onPressed: (_) {}),
        ],
      ),
      tree: const MzTableTree(column: 1),
      rowDetails: MzRowDetails(
        toggleColumn: 0,
        expanded: const {18},
        builder: (context, index) => SizedBox(
          height: 48,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('Detail for row $index'),
            ),
          ),
        ),
      ),
    ),
  };
}

final class _HeapMarks extends ChangeNotifier implements MzCellMarks {
  int? _flashedRow;

  void triggerFlash(int row) {
    _flashedRow = row;
    notifyListeners();
  }

  @override
  Set<Object> get markedColumns => const {2, 3, 4};

  @override
  bool flashesAt(Object rowKey, Object columnId) =>
      rowKey == _flashedRow && columnId == 3;

  @override
  bool isDirtyAt(Object rowKey, Object columnId) =>
      rowKey == _flashedRow && columnId == 4;

  @override
  bool isSavingAt(Object rowKey, Object columnId) => false;

  @override
  MzCellStyle? formatAt(Object rowKey, Object columnId) => null;

  @override
  List<MzTextMark>? textMarksAt(Object rowKey, Object columnId) => null;

  @override
  MzCellIcon? iconAt(Object rowKey, Object columnId) => null;

  @override
  MzCellBar? barAt(Object rowKey, Object columnId) => null;

  @override
  Iterable<Object>? get changedRowKeys =>
      _flashedRow == null ? null : [_flashedRow!];

  @override
  TextStyle get matchStyle => MzCellMarks.defaultMatchStyle;

  @override
  TextStyle get currentMatchStyle => MzCellMarks.defaultCurrentMatchStyle;

  @override
  TextSpan spanOf(String text, List<MzTextMark> marks) => TextSpan(text: text);
}
