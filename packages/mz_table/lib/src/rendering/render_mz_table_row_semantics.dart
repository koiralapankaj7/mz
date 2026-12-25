import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzLazySemanticsMixin;
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/rendering/mz_cursor_range_marks.dart';
import 'package:mz_table/src/rendering/mz_row_cell.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/table/mz_table_semantics.dart';

/// The semantics of a [RenderMzTableRow]: its own node's words and
/// actions, and the nodes of its cells, kept from one update to the next
/// as `RenderParagraph` keeps its spans' nodes.
///
/// A painted cell is a child node of the row, as `RenderParagraph` builds
/// nodes for its spans; a widget cell's nodes come as the row's children,
/// tagged with their column ([MzCellSemanticsTag]), and go in their
/// cell's node. Everything it says it reads from what the row laid out,
/// so an update reads no cell.
@internal
final class MzRowSemantics {
  /// Creates an [MzRowSemantics] representing the semantics of [row].
  MzRowSemantics(this.row);

  /// The row whose nodes these are.
  final RenderMzTableRow row;

  // The checkbox node's tap: the child manager's, read as it comes.
  void _checkboxTapped() => row.childManager?.onCheckboxTap?.call();

  /// Describes the row's own node in [config]
  /// (`RenderObject.describeSemanticsConfiguration`).
  void describe(SemanticsConfiguration config) {
    config
      ..isSemanticBoundary = true
      ..explicitChildNodes = true
      ..role = .row;
    final role = row.role;
    final isDataOrGroup = role == .data || role == .group;
    if (isDataOrGroup && (row.selected ?? false)) config.isSelected = true;
    if (row.rowFocused) config.isFocused = true;
    final moves = row.moveActions?.value ?? const {};
    final own = row.semanticsActions;
    if ((own != null && own.isNotEmpty) || moves.isNotEmpty) {
      config.customSemanticsActions = {...?own, ...moves};
    }
    if (isDataOrGroup || role == .placeholder) config.indexInParent = row.index;
    final label = isDataOrGroup
        ? row.table?.rowPositionOf(row.index)
        : (role == .placeholder || role == .custom || role == .footer)
        ? row.label
        : null;
    if (label != null) {
      config
        ..label = label
        ..textDirection = row.textDirection;
    }
    if (row.disclosure?.expanded case final expanded?) {
      config.isExpanded = expanded;
      if (row.onToggle != null) {
        expanded ? config.onCollapse = _toggled : config.onExpand = _toggled;
        if (role == .group) config.onTap = _toggled;
      }
    }
    final resolver = row.table?.semantics;
    if (resolver != null &&
        !resolver.isDisabled &&
        row.owner?.semanticsOwner != null) {
      final scopeId = row.table?.semanticsId;
      final target = switch (role) {
        .header => MzTableHeaderRowTarget(scopeId: scopeId),
        .filter => MzTableFilterRowTarget(scopeId: scopeId),
        .band => null,
        .data => () {
          final meta = row.table?.rowSemanticsMeta?.call(row.index);
          return MzTableRowTarget(
            scopeId: scopeId,
            kind: MzTableRowSemanticKind.data,
            rowIndex: row.index,
            rowKey: row.rowKey,
            groupKey: row.groupKey ?? meta?.groupKey,
            depth: row.rowDepth != 0 ? row.rowDepth : (meta?.depth ?? 0),
          );
        }(),
        .group => MzTableRowTarget(
          scopeId: scopeId,
          kind: MzTableRowSemanticKind.group,
          rowIndex: row.index,
          rowKey: row.rowKey,
          groupKey: row.groupKey,
          depth: row.rowDepth,
        ),
        .footer => MzTableRowTarget(
          scopeId: scopeId,
          kind: MzTableRowSemanticKind.footer,
          rowIndex: row.index,
          rowKey: row.rowKey,
          groupKey: row.groupKey,
          depth: row.rowDepth,
        ),
        .placeholder => MzTableRowTarget(
          scopeId: scopeId,
          kind: MzTableRowSemanticKind.placeholder,
          rowIndex: row.index,
          rowKey: row.rowKey,
          groupKey: row.groupKey,
          depth: row.rowDepth,
        ),
        .custom => MzTableRowTarget(
          scopeId: scopeId,
          kind: MzTableRowSemanticKind.custom,
          rowIndex: row.index,
          rowKey: row.rowKey,
          groupKey: row.groupKey,
          depth: row.rowDepth,
        ),
      };
      if (target != null) {
        resolver.applyTo(
          config,
          target,
          textDirection: row.textDirection,
          preserveRole: true,
          preserveBoundary: true,
        );
      }
    }
  }

  void _toggled() => row.onToggle?.call();

  static bool _nodeFocused(SemanticsNode node) {
    if (node.flagsCollection.isFocused == .isTrue) return true;
    var found = false;
    node.visitChildren((c) => !(found = _nodeFocused(c)));
    return found;
  }

  /// Puts the row's cells' nodes in [node], each holding its widget
  /// cell's [children] (`RenderObject.assembleSemanticsNode`).
  void assemble(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    // Painted cells are child nodes, as RenderParagraph builds nodes for
    // its spans; a widget cell's nodes come as children, tagged with their
    // column as RichText tags a WidgetSpan's
    // (PlaceholderSpanIndexSemanticsTag), each set wrapped in its cell. A
    // cell the window lays out but does not show is a hidden node, as a
    // viewport's children in its cache area are; one that shows reads as
    // the part that shows (a band cell rising over the rows above reaches
    // up with it).
    final pass = _CellPass(row, children);
    final solution = row.solution;
    final (nodes, kept) = (<SemanticsNode>[], <Object, SemanticsNode>{});
    final nextChildX = <SemanticsNode, (Matrix4?, double)>{};
    for (final cell
        in solution == null ? const <MzRowCell>[] : row.windowCells) {
      final id = cell.column.id;
      if (row.role == .band &&
          cell.group == null &&
          cell.child == null &&
          !pass.childrenOf.containsKey(id)) {
        continue;
      }
      final natural = _naturalSpanOf(solution!, cell);
      if (natural == null || natural.$2 <= natural.$1) continue;
      final shown = _shownPartOf(solution, cell, natural);
      final rect = _rectOf(cell, shown ?? natural);
      var inner = pass.childrenOf[id] ?? const <SemanticsNode>[];
      _moveChildren(cell, inner, nextChildX);
      final cellConfig = SemanticsConfiguration()
        ..role = pass.cellRole
        ..isHidden = config.isHidden || shown == null;
      if (pass.focused == id &&
          !row.showsEditor(id) &&
          !inner.any(_nodeFocused)) {
        cellConfig.isFocused = true;
      }
      final enabled = row.cellEnabled(cell);
      _describeState(cell, cellConfig, pass, enabled: enabled);
      if ((row.role == .data || row.role == .group) &&
          id == row.checkboxColumn) {
        inner = [_checkboxIn(cell, rect, pass)];
      } else if (cell.child == null) {
        _describePainted(cell, cellConfig, pass, enabled: enabled);
      }
      if (row.role == .header) {
        _describeHeader(cell, cellConfig);
      } else {
        _describeHints(cell, cellConfig, pass);
      }
      _applyApp(cell, cellConfig, pass);
      // Where a move's slide shows the cell.
      final slide = row.plan.slideOf(id);
      final slid = slide == 0 ? rect : rect.shift(Offset(slide, 0));
      nodes.add(kept[id] = _nodeOf(id, slid, cellConfig, inner));
    }
    _cellNodes = kept;
    _childX = nextChildX;
    MzLazySemanticsMixin.markDirtyIfIdentifierChanged(node, config);
    node.updateWith(config: config, childrenInInversePaintOrder: nodes);
  }

  Rect _rectOf(MzRowCell cell, (double, double) span) {
    final (start, end) = span;
    final (w, h) = (row.size.width, row.size.height);
    return row.rtl
        ? Rect.fromLTRB(w - end, -cell.rise, w - start, h)
        : Rect.fromLTRB(start, -cell.rise, end, h);
  }

  // Flutter 3.47 caches child semantics geometry across paint-only scrolls
  // when a semantic boundary is also a relayout boundary (this row), so
  // widget cell nodes keep their pre-scroll transform until rebuilt. Apply
  // the horizontal delta to any child whose transform Flutter kept as-is.
  void _moveChildren(
    MzRowCell cell,
    List<SemanticsNode> children,
    Map<SemanticsNode, (Matrix4?, double)> nextChildX,
  ) {
    if (cell.child == null || children.isEmpty) return;
    final place = row.cellPlaceOf(cell);
    if (place == null) return;
    final left = place.$1;
    for (final child in children) {
      final current = child.transform;
      if (_childX[child] case (final prevMatrix, final prevX)
          when identical(current, prevMatrix) && left != prevX) {
        final next = Matrix4.translationValues(left - prevX, 0, 0);
        if (current != null) next.multiply(current);
        child.transform = next;
        nextChildX[child] = (next, left);
      } else {
        nextChildX[child] = (current, left);
      }
    }
  }

  // Whether the cell is enabled and selected, its actions, and its place.
  void _describeState(
    MzRowCell cell,
    SemanticsConfiguration config,
    _CellPass pass, {
    required bool enabled,
  }) {
    // The app's cell state (`MzTableRow.cells` `cellSemantics`): what it
    // leaves out is the row's (enabled, not selected), as the 1.x table's.
    cell.heard = row.cellText?.semanticsOf(cell.column);
    if (cell.heard case final state?) {
      config
        ..isEnabled = state.enabled ?? true
        ..isSelected = state.selected ?? false;
      if (state.focused ?? false) config.isFocused = true;
      if (state.actions case final actions? when actions.isNotEmpty) {
        config.customSemanticsActions = actions;
      }
    }
    // Its place among the shown columns, as the 1.x table's cells said it.
    if (pass.cellPosition != null) {
      if (pass.placeOf(cell) case final at?) config.indexInParent = at;
    }
    if (row.role != .data) return;
    if (!pass.rowEnabled || !enabled) config.isEnabled = false;
    if (pass.rowEnabled && pass.isInRange(cell)) config.isSelected = true;
  }

  // The painted box is a checkbox in its cell, as `DataTable`'s
  // checkbox column holds a `Checkbox`: a checked state and a tap,
  // named after the row (its first text).
  SemanticsNode _checkboxIn(MzRowCell cell, Rect rect, _CellPass pass) {
    final toggles = row.childManager?.onCheckboxTap != null;
    final box = (_checkboxNode ??= SemanticsNode(
      showOnScreen: row.showOnScreen,
    ))..rect = rect;
    final config = SemanticsConfiguration()
      ..label = [
        cell.column.labelOr(pass.untitled),
        ?_firstText,
      ].where((part) => part.isNotEmpty).join(' ')
      ..textDirection = row.textDirection
      ..isChecked = row.selected ?? false
      ..isCheckStateMixed = row.selected == null
      ..isEnabled = toggles;
    if (toggles) config.onTap = _checkboxTapped;
    pass.resolver?.applyTo(
      config,
      MzTableRowCheckboxTarget(
        scopeId: pass.scopeId,
        rowIndex: row.index,
        rowKey: row.rowKey,
      ),
      textDirection: row.textDirection,
    );
    MzLazySemanticsMixin.markDirtyIfIdentifierChanged(box, config);
    return box..updateWith(config: config);
  }

  // What a cell without a widget says.
  void _describePainted(
    MzRowCell cell,
    SemanticsConfiguration config,
    _CellPass pass, {
    required bool enabled,
  }) {
    final id = cell.column.id;
    if (row.childManager?.onCellTap case final onTap?
        when row.role == .data && enabled) {
      // A tappable cell is a button, as a 1.x cell with a tap was.
      config
        ..isButton = true
        ..onTap = () => onTap(id);
    }
    if (cell.spoken ?? cell.shown case final text?) {
      // The text the row laid out (or its spoken words, read in the
      // layout): a semantics update reads no cell.
      config
        ..label = text
        ..textDirection = row.textDirection;
      // Screen readers hear which column a footer total is of, as a
      // `Semantics(hint:)` around a total cell's text did.
      if (row.role == .footer &&
          (row.cellText?.isTotal(cell.column) ?? false)) {
        config.hint = cell.column.labelOr(pass.untitled);
      }
    }
  }

  void _describeHeader(MzRowCell cell, SemanticsConfiguration config) {
    // The cursor's header cell has the screen reader's focus.
    final isFocused = cell.column.id == row.marksSignature;
    if (isFocused) config.isFocused = true;
    if (cell.column.headerTooltip case final tip?) {
      config
        ..tooltip = tip
        ..textDirection = row.textDirection;
    }
    final words = row.headerWords?.call(cell.column);
    if (words == null) return;
    config.textDirection = row.textDirection;
    if (words.label case final label?
        when cell.child != null || config.label.isEmpty) {
      config.label = label;
    }
    if (words.onFocus case final focus?) {
      config
        ..isFocused = isFocused
        ..onFocus = focus;
    }
    if (words.value case final value?) config.value = value;
    if (words.onTap case final tap?) {
      config.onTap = tap;
      if (words.tapHint case final hint?) {
        config.hintOverrides = .new(onTapHint: hint);
      }
    }
    final actions = <CustomSemanticsAction, VoidCallback>{
      if ((words.menuLabel, words.onMenu) case (final label?, final open?))
        CustomSemanticsAction(label: label): open,
      ...?words.moveActions,
    };
    if (actions.isNotEmpty) config.customSemanticsActions = actions;
  }

  // Screen readers hear the cell's place, the note, the tooltip, the cell's
  // validation message and, last, that it edits.
  void _describeHints(
    MzRowCell cell,
    SemanticsConfiguration config,
    _CellPass pass,
  ) {
    final id = cell.column.id;
    final edits = row.role == .data ? row.edits : null;
    final strings = edits?.localizations;
    final editable =
        !row.showsEditor(id) &&
        (edits?.edits(
              id,
              row: row.index,
              rowKey: row.rowKey,
              enabled: pass.rowEnabled,
            ) ??
            false);
    final hint = [
      ?pass.positionOf(cell),
      if (row.tooltips != null) ...[
        if (cell.note case final note?) pass.words.cellNote(note),
        if (cell.tip case final tip? when tip.isNotEmpty) tip,
      ],
      if (edits?.errors?[id] case final result?)
        mzValidationText(result, strings!),
      if (cell.saving) (strings ?? pass.words).savingCell,
      if (editable) strings!.editableCell,
    ];
    if (hint.isNotEmpty) {
      config
        ..hint = hint.join(', ')
        ..textDirection = row.textDirection;
    }
    if (row.childManager case final manager? when editable) {
      config.customSemanticsActions = {
        ...config.customSemanticsActions,
        CustomSemanticsAction(label: strings!.editCell): () =>
            manager.editCell(id),
      };
    }
  }

  // What the app's resolver says about the cell.
  void _applyApp(
    MzRowCell cell,
    SemanticsConfiguration config,
    _CellPass pass,
  ) {
    final resolver = pass.resolver;
    if (resolver == null) return;
    final id = cell.column.id;
    final columnIndex = pass.placeOf(cell) ?? 0;
    final target = switch (row.role) {
      .header => MzTableHeaderCellTarget(
        scopeId: pass.scopeId,
        columnId: id,
        columnIndex: columnIndex,
      ),
      .band => switch (cell.group) {
        null => null,
        final group => MzTableHeaderBandTarget(
          scopeId: pass.scopeId,
          groupId: group.id,
          depth: row.band?.index ?? 0,
        ),
      },
      .filter => null,
      .footer when row.index < 0 => null,
      .data ||
      .group ||
      .custom ||
      .placeholder ||
      .footer => MzTableCellTarget(
        scopeId: pass.scopeId,
        rowIndex: row.index,
        rowKey: row.rowKey,
        columnId: id,
        columnIndex: columnIndex,
      ),
    };
    if (target == null) return;
    resolver.applyTo(
      config,
      target,
      textDirection: row.textDirection,
      preserveRole: true,
    );
  }

  // The node of the cell of column [id], the last update's where it can be.
  SemanticsNode _nodeOf(
    Object id,
    Rect rect,
    SemanticsConfiguration config,
    List<SemanticsNode> children,
  ) {
    final prev = _cellNodes[id];
    // Work around Flutter 3.47.x web LabelAndValue cleanup detaching its
    // sized span without clearing the cached representation, which leaves a
    // cell's DOM text empty after clearing its label (e.g. inline edit).
    final canKeep =
        prev != null &&
        !(prev.label.isEmpty && config.label.isNotEmpty) &&
        !(prev.hasChildren && children.isEmpty);
    final node =
        (canKeep ? prev : SemanticsNode(showOnScreen: row.showOnScreen))
          ..rect = rect;
    if (canKeep) {
      MzLazySemanticsMixin.markDirtyIfIdentifierChanged(node, config);
    }
    return node
      ..updateWith(config: config, childrenInInversePaintOrder: children);
  }

  // The logical span of [cell] at the current offsets, unclipped by its
  // region: where it would paint.
  (double, double)? _naturalSpanOf(MzColumnSolution solution, MzRowCell cell) {
    final id = cell.column.id;
    final first =
        cell.region == .leadingScrollArea || cell.region == .trailingScrollArea
        ? row.areaSpanOf(solution, id, cell.region)
        : solution.shownSpanOf(
            id,
            scroll: row.bodyPixels,
            leadingScrollAreaScroll: row.leadingPixels,
            trailingScrollAreaScroll: row.trailingPixels,
          );
    // A merged band cell spans its leaves from its first one.
    if (first == null || cell.ids.isEmpty) return first;
    return (first.$1, first.$1 + cell.width);
  }

  // The part of [natural], [cell]'s span, that shows: inside its region,
  // and for a body cell not under the scrolled-past cells stuck at the
  // body's edges; null when none of it does.
  (double, double)? _shownPartOf(
    MzColumnSolution s,
    MzRowCell cell,
    (double, double) natural,
  ) {
    final (r0, r1) = switch (cell.region) {
      .leading || .trailing => natural,
      .leadingScrollArea => (
        s.leadingScrollAreaStart,
        s.leadingScrollAreaStart + s.leadingScrollAreaWidth,
      ),
      .trailingScrollArea => (
        s.trailingScrollAreaStart,
        s.trailingScrollAreaStart + s.trailingScrollAreaWidth,
      ),
      .none => switch (s.stuckWidths(row.bodyPixels)) {
        (final lead, final trail) => (
          s.leadingPinnedWidth + lead,
          s.viewportWidth - s.trailingPinnedWidth - trail,
        ),
      },
      _ => (s.leadingPinnedWidth, s.viewportWidth - s.trailingPinnedWidth),
    };
    final start = math.max(natural.$1, r0);
    final end = math.min(natural.$2, r1);
    return end - start > kMzEdgeTolerance ? (start, end) : null;
  }

  Map<Object, SemanticsNode> _cellNodes = const {};
  Map<SemanticsNode, (Matrix4?, double)> _childX = const {};

  /// The cell semantics nodes the row keeps for its next update: for
  /// tests, as `RenderParagraph` keeps its span nodes.
  int get cellNodeCount => _cellNodes.length;

  // The checkbox column's checkbox node, kept across updates as
  // [_cellNodes] are.
  SemanticsNode? _checkboxNode;

  // The first text the row laid out, other than the checkbox column's
  // (what a row's checkbox is named after).
  String? get _firstText {
    for (final cell in row.windowCells) {
      if (cell.column.id == row.checkboxColumn) continue;
      if (cell.shown case final shown? when shown.isNotEmpty) return shown;
    }
    return null;
  }

  /// Lets go of the nodes kept for the next update
  /// (`RenderObject.clearSemantics`).
  void clear() {
    _cellNodes = const {};
    _childX = const {};
    _checkboxNode = null;
  }
}

// What the cells of a row share in one update of their nodes.
final class _CellPass {
  _CellPass(this.row, Iterable<SemanticsNode> children)
    : childrenOf = _byColumn(children);

  final RenderMzTableRow row;

  /// The nodes of the widget cells, by the column they are tagged with.
  final Map<Object, List<SemanticsNode>> childrenOf;

  static Map<Object, List<SemanticsNode>> _byColumn(
    Iterable<SemanticsNode> children,
  ) {
    final byColumn = <Object, List<SemanticsNode>>{};
    for (final child in children) {
      for (final tag in child.tags ?? const <SemanticsTag>{}) {
        if (tag is MzCellSemanticsTag) {
          (byColumn[tag.columnId] ??= []).add(child);
        }
      }
    }
    return byColumn;
  }

  SemanticsRole get cellRole =>
      row.role == .header || row.role == .band ? .columnHeader : .cell;

  /// Whether the row is enabled, asked of the app's row style once.
  late final bool rowEnabled = row.isRowEnabled;

  /// The column of the cell that holds the cursor while the table has the
  /// focus.
  late final Object? focused = row.role == .data
      ? row.cursorMarks?.cursorColumnOf(row.index, row.rowKey)
      : null;

  /// The app's resolver, while there is one to ask.
  late final MzTableSemanticsResolver? resolver =
      switch (row.table?.semantics) {
        final resolver?
            when !resolver.isDisabled && row.owner?.semanticsOwner != null =>
          resolver,
        _ => null,
      };

  String? get scopeId => row.table?.semanticsId;

  // The table, for a data or group row, whose cells say their place.
  late final RenderMzTableNode? _table = row.role == .data || row.role == .group
      ? row.table
      : null;

  late final MzCellPositionLabel? cellPosition = _table?.rowWords?.cellPosition;

  /// The words of the table around a data or group row.
  MzTableLocalizations get words =>
      _table?.words ?? const DefaultMzTableLocalizations();

  /// The name of a column whose header shows none. A column is named as its
  /// header shows it, never by an id the header does not show
  /// (`MzColumn.labelOr`).
  String get untitled => row.table?.words?.untitledColumn ?? '';

  // The shown columns in their order, where a cell says or tells its place.
  late final Map<Object, int>? _places =
      cellPosition == null && resolver == null
      ? null
      : {
          for (final (i, column)
              in row.plan.displayLeavesAt(row.size.width).indexed)
            column.id: i,
        };

  int? placeOf(MzRowCell cell) => _places?[cell.column.id];

  /// Where [cell] stands ("Name, row 2 of 3, column 1 of 2"), in the table's
  /// words. A group row's label cell stands for the row, whose node says the
  /// place.
  String? positionOf(MzRowCell cell) {
    final at = placeOf(cell);
    if (at == null || (row.role == .group && row.isLabel(cell.column.id))) {
      return null;
    }
    return cellPosition?.call(
      header: cell.column.labelOr(untitled),
      row: row.index + 1,
      rowCount: _table!.rowCount,
      column: at + 1,
      columnCount: _places!.length,
    );
  }

  // The selected ranges of the row, as it paints them.
  late final ({
    Map<Object, int> indexById,
    List<MzColumn> leaves,
    MzCursorRangeMarks marks,
    List<(int, int, int, int)> rects,
  })?
  _ranges = switch ((row.markLeaves, row.cursorMarks)) {
    (final leaves?, final marks?) => () {
      final indexById = row.leafIndexOf(leaves);
      return (
        marks: marks,
        leaves: leaves,
        indexById: indexById,
        rects: marks.resolveRects(
          leaves,
          marks.shownRangesFor(row.solution),
          indexById,
          row.solution,
        ),
      );
    }(),
    _ => null,
  };

  /// Whether a selected range holds [cell].
  bool isInRange(MzRowCell cell) {
    final ranges = _ranges;
    final at = ranges?.indexById[cell.column.id] ?? -1;
    return at >= 0 &&
        ranges!.marks.isSelectedIn(
          row.index,
          at,
          ranges.leaves,
          ranges.rects,
          end: row.lastPlaceOf(cell, at),
        );
  }
}
