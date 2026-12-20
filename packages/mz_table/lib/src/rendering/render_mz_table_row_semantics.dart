import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/rendering/mz_row_cell.dart';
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
        if (resolver.resolve(target) case final props?) {
          mzApplySemanticsProperties(
            config,
            props,
            textDirection: row.textDirection,
            preserveRole: true,
            preserveBoundary: true,
          );
        }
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
    final byColumn = <Object, List<SemanticsNode>>{};
    for (final child in children) {
      for (final tag in child.tags ?? const <SemanticsTag>{}) {
        if (tag is MzCellSemanticsTag) {
          (byColumn[tag.columnId] ??= []).add(child);
        }
      }
    }
    final cellRole = row.role == .header || row.role == .band
        ? SemanticsRole.columnHeader
        : SemanticsRole.cell;
    final solution = row.solution;
    final (nodes, kept) = (<SemanticsNode>[], <Object, SemanticsNode>{});
    final nextChildX = <SemanticsNode, (Matrix4?, double)>{};
    // The cell that holds the cursor while the table has the focus.
    final focused = row.role == .data
        ? row.cursorMarks?.cursorColumnOf(row.index, row.rowKey)
        : null;
    // A data or group row cell's hint starts with its place ("Name, row 2
    // of 3, column 1 of 2"), in the table's words: the shown columns in
    // their order. A group row's label cell stands for the row, whose
    // node says the place.
    final table = row.role == .data || row.role == .group ? row.table : null;
    final cellPosition = table?.rowWords?.cellPosition;
    final rawResolver = row.table?.semantics;
    final resolver =
        rawResolver != null &&
            !rawResolver.isDisabled &&
            row.owner?.semanticsOwner != null
        ? rawResolver
        : null;
    final scopeId = resolver == null ? null : row.table?.semanticsId;
    // A column is named as its header shows it, never by an id the header
    // does not show (`MzColumn.labelOr`).
    final untitled = row.table?.words?.untitledColumn ?? '';
    final shownLeaves = cellPosition == null && resolver == null
        ? null
        : row.plan.displayLeavesAt(row.size.width);
    final places = shownLeaves == null
        ? null
        : {for (final (i, c) in shownLeaves.indexed) c.id: i};
    // A data row's cells say whether the range holds them and, on a
    // disabled row, that they are disabled, as `DataCell`s of a disabled
    // `DataRow` do: the range from the marks, as the row paints it.
    final rowEnabled = row.rowStyle?.enabled ?? true;
    final leaves = row.markLeaves;
    final leafIndex = leaves == null ? null : row.leafIndexOf(leaves);
    final marks = leaves == null ? null : row.cursorMarks;
    final rects = marks?.resolveRects(
      leaves!,
      marks.shownRangesFor(solution),
      leafIndex!,
    );
    for (final cell
        in solution == null ? const <MzRowCell>[] : row.windowCells) {
      final id = cell.column.id;
      if (row.role == .band &&
          cell.group == null &&
          cell.child == null &&
          !byColumn.containsKey(id)) {
        continue;
      }
      final natural = _naturalSpanOf(solution!, cell);
      if (natural == null || natural.$2 <= natural.$1) continue;
      final shown = _shownPartOf(solution, cell, natural);
      final (start, end) = shown ?? natural;
      final top = -cell.rise;
      final (w, h) = (row.size.width, row.size.height);
      final rect = row.rtl
          ? Rect.fromLTRB(w - end, top, w - start, h)
          : Rect.fromLTRB(start, top, end, h);
      // Where a move's slide shows the cell.
      final slide = row.plan.slideOf(id);
      var inner = byColumn[id] ?? const <SemanticsNode>[];
      // Flutter 3.47 caches child semantics geometry across paint-only scrolls
      // when a semantic boundary is also a relayout boundary (this row), so
      // widget cell nodes keep their pre-scroll transform until rebuilt. Apply
      // the horizontal delta to any child whose transform Flutter kept as-is.
      if (row.cellPlaceOf(cell) case (final left, _)
          when cell.child != null && inner.isNotEmpty) {
        for (final child in inner) {
          final current = child.transform;
          if (_childX[child] case (final prevMatrix, final prevX)
              when identical(current, prevMatrix) && left != prevX) {
            final dx = left - prevX;
            final next = current == null
                ? Matrix4.translationValues(dx, 0, 0)
                : (Matrix4.translationValues(dx, 0, 0)..multiply(current));
            child.transform = next;
            nextChildX[child] = (next, left);
          } else {
            nextChildX[child] = (current, left);
          }
        }
      }
      final cellConfig = SemanticsConfiguration()
        ..role = cellRole
        ..isHidden = config.isHidden || shown == null;
      if (focused == id && !row.showsEditor(id) && !inner.any(_nodeFocused)) {
        cellConfig.isFocused = true;
      }
      // The app's cell state (`MzTableRow.cells` `cellSemantics`): what it
      // leaves out is the row's (enabled, not selected), as the 1.x table's.
      cell.heard = row.cellText?.semanticsOf(cell.column);
      if (cell.heard case final state?) {
        cellConfig
          ..isEnabled = state.enabled ?? true
          ..isSelected = state.selected ?? false;
        if (state.focused ?? false) cellConfig.isFocused = true;
        if (state.actions case final actions? when actions.isNotEmpty) {
          cellConfig.customSemanticsActions = actions;
        }
      }
      // Its place among the shown columns, as the 1.x table's cells said it.
      if (cellPosition != null) {
        if (places?[id] case final at?) cellConfig.indexInParent = at;
      }
      final cellEnabled = row.cellEnabled(cell);
      if (row.role == .data) {
        if (!rowEnabled || !cellEnabled) cellConfig.isEnabled = false;
        final at = leafIndex?[id] ?? -1;
        if (at >= 0 &&
            marks!.isSelectedIn(
              row.index,
              at,
              leaves!,
              rects!,
              end: row.lastPlaceOf(cell, at),
            )) {
          cellConfig.isSelected = true;
        }
      }
      if ((row.role == .data || row.role == .group) &&
          id == row.checkboxColumn) {
        // The painted box is a checkbox in its cell, as `DataTable`'s
        // checkbox column holds a `Checkbox`: a checked state and a tap,
        // named after the row (its first text).
        final toggles = row.childManager?.onCheckboxTap != null;
        final box = (_checkboxNode ??= SemanticsNode(
          showOnScreen: row.showOnScreen,
        ))..rect = rect;
        final boxConfig = SemanticsConfiguration()
          ..label = [
            cell.column.labelOr(untitled),
            ?_firstText,
          ].where((part) => part.isNotEmpty).join(' ')
          ..textDirection = row.textDirection
          ..isChecked = row.selected ?? false
          ..isCheckStateMixed = row.selected == null
          ..isEnabled = toggles;
        if (toggles) boxConfig.onTap = _checkboxTapped;
        if (resolver != null) {
          if (resolver.resolve(
                MzTableRowCheckboxTarget(
                  scopeId: scopeId,
                  rowIndex: row.index,
                  rowKey: row.rowKey,
                ),
              )
              case final cbProps?) {
            mzApplySemanticsProperties(
              boxConfig,
              cbProps,
              textDirection: row.textDirection,
            );
          }
        }
        if (box.identifier != boxConfig.identifier) {
          box.areUserActionsBlocked = !box.areUserActionsBlocked;
        }
        box.updateWith(config: boxConfig);
        inner = [box];
      } else if (cell.child == null) {
        if (row.childManager?.onCellTap case final onTap?
            when row.role == .data && cellEnabled) {
          // A tappable cell is a button, as a 1.x cell with a tap was.
          cellConfig
            ..isButton = true
            ..onTap = () => onTap(id);
        }
        if (cell.spoken ?? cell.shown case final text?) {
          // The text the row laid out (or its spoken words, read in the
          // layout): a semantics update reads no cell.
          cellConfig
            ..label = text
            ..textDirection = row.textDirection;
          // Screen readers hear which column a footer total is of, as a
          // `Semantics(hint:)` around a total cell's text did.
          if (row.role == .footer && cell.column.aggregate != null) {
            cellConfig.hint = cell.column.labelOr(untitled);
          }
        }
      }
      if (row.role == .header) {
        // The cursor's header cell has the screen reader's focus.
        if (id == row.marksSignature) cellConfig.isFocused = true;
        if (cell.column.headerTooltip case final tip?) {
          cellConfig
            ..tooltip = tip
            ..textDirection = row.textDirection;
        }
        if (row.headerWords?.call(cell.column) case final words?) {
          cellConfig.textDirection = row.textDirection;
          if ((words.label, cell.child) case (final l?, _?)) {
            cellConfig.label = l;
          }
          if (words.onFocus case final focus?) {
            cellConfig
              ..isFocused = id == row.marksSignature
              ..onFocus = focus;
          }
          if (words.value case final value?) cellConfig.value = value;
          if (words.onTap case final tap?) {
            cellConfig.onTap = tap;
            if (words.tapHint case final hint?) {
              cellConfig.hintOverrides = .new(onTapHint: hint);
            }
          }
          if ((words.menuLabel, words.onMenu) case (final l?, final open?)) {
            cellConfig.customSemanticsActions = {
              CustomSemanticsAction(label: l): open,
            };
          }
        }
      } else {
        // Screen readers hear the note, the tooltip, the cell's validation
        // message and, last, that it edits.
        final edits = row.role == .data ? row.edits : null;
        final strings = edits?.localizations;
        final editable =
            !row.showsEditor(id) &&
            (edits?.edits(
                  id,
                  row: row.index,
                  rowKey: row.rowKey,
                  enabled: rowEnabled,
                ) ??
                false);
        final hint = [
          if (cellPosition != null)
            if (places?[id] case final at?
                when row.role != .group || !row.isLabel(id))
              cellPosition(
                header: cell.column.labelOr(untitled),
                row: row.index + 1,
                rowCount: table!.rowCount,
                column: at + 1,
                columnCount: shownLeaves!.length,
              ),
          if (row.tooltips != null) ...[
            if (cell.note case final note?)
              (table?.words ?? const DefaultMzTableLocalizations()).cellNote(
                note,
              ),
            if (cell.tip case final tip? when tip.isNotEmpty) tip,
          ],
          if (edits?.errors?[id] case final result?)
            mzValidationText(result, strings!),
          if (cell.saving)
            (strings ?? table?.words ?? const DefaultMzTableLocalizations())
                .savingCell,
          if (editable) strings!.editableCell,
        ];
        if (hint.isNotEmpty) {
          cellConfig
            ..hint = hint.join(', ')
            ..textDirection = row.textDirection;
        }
        if (row.childManager case final manager? when editable) {
          cellConfig.customSemanticsActions = {
            ...cellConfig.customSemanticsActions,
            CustomSemanticsAction(label: strings!.editCell): () =>
                manager.editCell(id),
          };
        }
      }
      if (resolver != null) {
        final colIndex = places?[id] ?? 0;
        final cellTarget = switch (row.role) {
          .header => MzTableHeaderCellTarget(
            scopeId: scopeId,
            columnId: id,
            columnIndex: colIndex,
          ),
          .band =>
            cell.group == null
                ? null
                : MzTableHeaderBandTarget(
                    scopeId: scopeId,
                    groupId: cell.group!.id,
                    depth: row.band?.index ?? 0,
                  ),
          .filter => null,
          .footer when row.index < 0 => null,
          .data ||
          .group ||
          .custom ||
          .placeholder ||
          .footer => MzTableCellTarget(
            scopeId: scopeId,
            rowIndex: row.index,
            rowKey: row.rowKey,
            columnId: id,
            columnIndex: colIndex,
          ),
        };
        if (cellTarget != null) {
          if (resolver.resolve(cellTarget) case final props?) {
            mzApplySemanticsProperties(
              cellConfig,
              props,
              textDirection: row.textDirection,
              preserveRole: true,
            );
          }
        }
      }
      final prev = _cellNodes[id];
      // Work around Flutter 3.47.x web LabelAndValue cleanup detaching its
      // sized span without clearing the cached representation, which leaves a
      // cell's DOM text empty after clearing its label (e.g. inline edit).
      final recreate =
          prev != null &&
          ((prev.label.isEmpty && cellConfig.label.isNotEmpty) ||
              (prev.hasChildren && inner.isEmpty));
      final cellNode = kept[id] =
          (recreate || prev == null
                ? SemanticsNode(showOnScreen: row.showOnScreen)
                : prev)
            ..rect = slide == 0 ? rect : rect.shift(Offset(slide, 0));
      if (!recreate && cellNode.identifier != cellConfig.identifier) {
        cellNode.areUserActionsBlocked = !cellNode.areUserActionsBlocked;
      }
      cellNode.updateWith(
        config: cellConfig,
        childrenInInversePaintOrder: inner,
      );
      nodes.add(cellNode);
    }
    _cellNodes = kept;
    _childX = nextChildX;
    if (node.identifier != config.identifier) {
      node.areUserActionsBlocked = !node.areUserActionsBlocked;
    }
    node.updateWith(config: config, childrenInInversePaintOrder: nodes);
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
    return end > start ? (start, end) : null;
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
