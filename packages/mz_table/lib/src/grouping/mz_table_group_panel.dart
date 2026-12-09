/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/grouping/mz_table_grouping.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/rows/mz_row_decoration.dart';
import 'package:mz_table/src/rows/mz_row_reordering.dart';
import 'package:mz_table/src/theme/mz_table_slots.dart';
import 'package:mz_table/src/theme/mz_table_theme.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

// ============================================================================
// MzTableGroupPanel: drag columns here to group rows
// ============================================================================
//
// A drop area (usually above the table) showing the grouped columns as
// chips, outermost first. A header cell dropped on it groups by its column;
// chips drag to reorder the grouping and remove themselves. A controlled
// widget: given the table's grouping it shows its groupedColumns and reports
// every change through onGroupingChanged; the app groups its rows and builds
// the panel and the table with the new grouping.

/// Data passed to [MzGroupChip] and [MzGroupChipBuilder] describing a single
/// grouped column chip.
@immutable
class MzGroupChipDetails {
  /// Creates an [MzGroupChipDetails] for [column] with display [label].
  const MzGroupChipDetails({
    required this.column,
    required this.label,
    this.onRemove,
    this.removeTooltip,
  });

  /// The grouped or dragged column.
  final MzColumn column;

  /// The display label resolved for [column] (from [MzColumn.label] or the
  /// localized untitled fallback).
  final String label;

  /// Callback that removes [column] from the active grouping, or `null` when
  /// the grouping is read-only or when rendering drag feedback.
  final VoidCallback? onRemove;

  /// The localized tooltip and accessibility label for the remove button (from
  /// [MzTableLocalizations.ungroup]), or `null` when not removable.
  final String? removeTooltip;
}

/// Signature for callbacks configured on [MzTableSlots.groupChipBuilder] that
/// build a custom chip widget for [MzTableGroupPanel].
typedef MzGroupChipBuilder = Widget Function(
  BuildContext context,
  MzGroupChipDetails details,
);

/// Interactive drag-to-group drop bar displaying the grouped columns of an
/// [MzTable] or [MzSliverTable] as reorderable chips.
///
/// Renders [MzTableGrouping.groupedColumns] (outermost first) as [MzGroupChip]
/// widgets, or [hint] when no columns are grouped. Dragging a table header cell
/// onto the panel groups by that column; dragging a chip onto another chip
/// reorders the grouping; activating a chip's remove control ungroups it.
/// Keyboard and screen-reader users can reorder focused chips with Alt+Left,
/// Alt+Right, and custom semantics reorder actions.
///
/// This is a controlled widget: it keeps no grouping state of its own and
/// reports every user change through [MzTableGrouping.onGroupingChanged]. When
/// [MzTableGrouping.onGroupingChanged] is `null`, the panel is read-only and
/// hides remove controls and drag reordering.
///
/// Default height, fill, and hint typography come from
/// [MzTableThemeData.groupPanelTheme], and the active drag-over fill uses the
/// hovered state of [MzTableThemeData.rowDecoration].
///
/// ```dart
/// Column(
///   children: [
///     MzTableGroupPanel(columns: columns, grouping: grouping),
///     Expanded(
///       child: MzTable(
///         delegate: delegate,
///         columns: columns,
///         grouping: grouping,
///       ),
///     ),
///   ],
/// )
/// ```
///
/// See also:
///
///  * [MzTableGrouping], which defines the grouping state and change callback.
///  * [MzGroupChip], the chip widget rendered for each grouped column.
class MzTableGroupPanel extends StatelessWidget {
  /// Creates an [MzTableGroupPanel] reflecting [grouping] over [columns].
  const MzTableGroupPanel({
    required this.columns,
    required this.grouping,
    super.key,
    this.height,
    this.hint,
  });

  /// The column definitions shared with the paired table
  /// ([MzSliverTable.columns]), used to resolve chip labels and validate
  /// dropped column identifiers.
  final List<MzColumnNode> columns;

  /// The table's grouping configuration ([MzSliverTable.grouping]).
  ///
  /// The panel renders [MzTableGrouping.groupedColumns] and dispatches edits to
  /// [MzTableGrouping.onGroupingChanged]. When
  /// [MzTableGrouping.onGroupingChanged] is `null`, the panel is read-only.
  final MzTableGrouping grouping;

  /// Fixed height of the group panel in logical pixels.
  ///
  /// When `null`, uses a minimum height of [MzTableThemeData.groupPanelHeight]
  /// scaled with the ambient text scale.
  final double? height;

  /// Placeholder widget displayed while [MzTableGrouping.groupedColumns] has no
  /// matching columns.
  ///
  /// Defaults to a single-line [Text] showing
  /// [MzTableLocalizations.groupPanelHint] when `null`.
  final Widget? hint;

  /// Returns whether rows can be grouped by [column] under [grouping].
  ///
  /// Requires a non-null [MzTableGrouping.onGroupingChanged] and excludes
  /// row-number columns and [MzRowReordering.handleColumnId].
  @internal
  static bool groups(MzTableGrouping? grouping, MzColumn? column) =>
      grouping?.onGroupingChanged != null &&
      column != null &&
      column.rowNumberStart == null &&
      column.id != MzRowReordering.handleColumnId;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(IterableProperty<MzColumnNode>('columns', columns))
      ..add(DiagnosticsProperty('grouping', grouping))
      ..add(DoubleProperty('height', height, defaultValue: null))
      ..add(DiagnosticsProperty('hint', hint, defaultValue: null));
  }

  List<Object> get _grouped => grouping.groupedColumns;

  // Reports the updated grouping through onGroupingChanged when changed.
  void _set(List<Object> next) {
    if (listEquals(next, _grouped)) return;
    grouping.onGroupingChanged?.call(MzGroupingChange(List.unmodifiable(next)));
  }

  // Inserts or moves id into the grouping at index (appending when null).
  void _group(Object id, {int? index}) {
    final next = [..._grouped]..remove(id);
    _set(next..insert((index ?? next.length).clamp(0, next.length), id));
  }

  // Moves or inserts moved relative to target's chip position.
  void _moveOnto(Object moved, Object target) {
    final g = _grouped;
    final from = g.indexOf(moved);
    final at = ([...g]..remove(moved)).indexOf(target);
    _group(moved, index: from >= 0 && from < g.indexOf(target) ? at + 1 : at);
  }

  bool _accepts(Map<Object, MzColumn> byId, Object id) =>
      groups(grouping, byId[id]);

  @override
  Widget build(BuildContext context) {
    final base = MzTableTheme.of(context);
    final theme = height != null
        ? base
        : mzTableThemeWithTextScale(
            base,
            DefaultTextStyle.of(context).style,
            MediaQuery.textScalerOf(context),
          );
    final strings = MzTableLocalizations.of(context);
    final panel = theme.groupPanelTheme;
    final byId = {for (final c in mzLeavesOf(columns)) c.id: c};
    final grouped = [for (final id in _grouped.toSet()) ?byId[id]];
    return DragTarget<Object>(
      onWillAcceptWithDetails: (d) => _accepts(byId, d.data),
      onAcceptWithDetails: (d) => _group(d.data),
      builder: (context, candidates, _) {
        final decoration = candidates.isNotEmpty
            ? theme.rowDecorationFor(WidgetState.hovered) ?? panel?.decoration
            : panel?.decoration;
        var content = grouped.isEmpty
            ? hint ??
                  Text(strings.groupPanelHint, maxLines: 1, overflow: .ellipsis)
            : SingleChildScrollView(
                scrollDirection: .horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < grouped.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      _chip(context, strings, byId, grouped, i),
                    ],
                  ],
                ),
              );
        if (panel?.textStyle case final style?) {
          content = DefaultTextStyle.merge(style: style, child: content);
        }
        return Container(
          decoration: _boxDecoration(decoration),
          constraints: height != null
              ? .tightFor(height: height)
              : BoxConstraints(minHeight: theme.groupPanelHeight),
          padding: const .symmetric(horizontal: 8),
          alignment: AlignmentDirectional.centerStart,
          child: content,
        );
      },
    );
  }

  Widget _chip(
    BuildContext context,
    MzTableLocalizations strings,
    Map<Object, MzColumn> byId,
    List<MzColumn> grouped,
    int index,
  ) {
    final column = grouped[index];
    final regroups = grouping.onGroupingChanged != null;
    final label = column.labelOr(strings.untitledColumn);
    Widget chip = MzGroupChip(
      details: MzGroupChipDetails(
        column: column,
        label: label,
        onRemove: regroups
            ? () => _set([
                for (final id in _grouped)
                  if (id != column.id) id,
              ])
            : null,
        removeTooltip: strings.ungroup(label),
      ),
    );
    if (!regroups) {
      return KeyedSubtree(key: ValueKey(column.id), child: chip);
    }
    // Keyboard and screen-reader users reorder through semantics actions,
    // as ReorderableListView offers them for its items.
    final words = WidgetsLocalizations.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // By the neighbour chip's id: grouped ids that are no column show no
    // chip, so a chip's place is not its place in the grouping.
    void move(int to) => _moveOnto(column.id, grouped[to].id);
    final (earlier, later) = (index > 0, index < grouped.length - 1);
    chip = Semantics(
      container: true,
      customSemanticsActions: {
        if (earlier)
          CustomSemanticsAction(
            label: rtl ? words.reorderItemRight : words.reorderItemLeft,
          ): () =>
              move(index - 1),
        if (later)
          CustomSemanticsAction(
            label: rtl ? words.reorderItemLeft : words.reorderItemRight,
          ): () =>
              move(index + 1),
      },
      child: chip,
    );
    // Alt+Left and Alt+Right (the arrows follow the screen) while the
    // focus is in the chip (its remove button).
    final (left, right) = rtl ? (later, earlier) : (earlier, later);
    chip = CallbackShortcuts(
      bindings: {
        if (left)
          const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): () =>
              move(rtl ? index + 1 : index - 1),
        if (right)
          const SingleActivator(LogicalKeyboardKey.arrowRight, alt: true): () =>
              move(rtl ? index - 1 : index + 1),
      },
      child: chip,
    );
    // Keyed by column: a moved chip keeps its state (the focus).
    return Draggable<Object>(
      key: ValueKey(column.id),
      data: column.id,
      feedback: MzGroupChip.feedback(context, column),
      childWhenDragging: Opacity(opacity: 0.4, child: chip),
      child: DragTarget<Object>(
        onWillAcceptWithDetails: (details) =>
            details.data != column.id && _accepts(byId, details.data),
        onAcceptWithDetails: (details) => _moveOnto(details.data, column.id),
        builder: (context, _, _) => chip,
      ),
    );
  }

  static BoxDecoration _boxDecoration(MzRowDecoration? decoration) =>
      BoxDecoration(
        color: decoration?.color,
        gradient: decoration?.gradient,
        border: decoration?.border,
        borderRadius: decoration?.borderRadius,
      );
}

/// Chip widget representing a single grouped column in an [MzTableGroupPanel].
///
/// Delegates to [MzTableSlots.groupChipBuilder] when present in scope.
/// Otherwise renders [MzGroupChipDetails.label] inside an outlined rounded box
/// styled from [MzTableTokens], with a trailing remove button whenever
/// [MzGroupChipDetails.onRemove] is non-null.
///
/// ```dart
/// MzGroupChip(
///   details: MzGroupChipDetails(
///     column: statusColumn,
///     label: 'Status',
///     onRemove: () => ungroup('status'),
///     removeTooltip: 'Ungroup Status',
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzTableGroupPanel], which displays a row of these chips.
///  * [MzTableSlots.groupChipBuilder], which overrides the chip presentation.
class MzGroupChip extends StatelessWidget {
  /// Creates an [MzGroupChip] for [details].
  const MzGroupChip({required this.details, super.key});

  /// The column metadata, label, and remove callback rendered by this chip.
  final MzGroupChipDetails details;

  /// Builds the drag-feedback chip shown in the overlay while dragging [column]
  /// toward an [MzTableGroupPanel], capturing inherited themes from [context].
  @internal
  static Widget feedback(BuildContext context, MzColumn column) =>
      InheritedTheme.captureAll(
        context,
        Directionality(
          textDirection: Directionality.of(context),
          child: MzGroupChip(
            details: MzGroupChipDetails(
              column: column,
              label: column.labelOr(
                MzTableLocalizations.of(context).untitledColumn,
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (MzTableSlots.maybeOf(context)?.groupChipBuilder case final slot?) {
      return slot(context, details);
    }
    final tokens = MzTableTokens.of(context);
    final (colors, sp, remove) = (
      tokens.colors,
      tokens.spacing,
      details.onRemove,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: .all(color: colors.outline),
        borderRadius: .circular(tokens.radii.large),
      ),
      child: Padding(
        padding: .fromSTEB(sp, sp / 2, remove == null ? sp : sp / 2, sp / 2),
        child: Row(
          mainAxisSize: .min,
          children: [
            Text(
              details.label,
              style: (tokens.typography.label ?? const TextStyle()).copyWith(
                color: colors.onSurface,
              ),
            ),
            if (remove != null)
              Semantics(
                button: true,
                label: details.removeTooltip,
                onTap: remove,
                excludeSemantics: true,
                child: FocusableActionDetector(
                  actions: {
                    ActivateIntent: CallbackAction<ActivateIntent>(
                      onInvoke: (_) {
                        remove();
                        return null;
                      },
                    ),
                  },
                  child: GestureDetector(
                    behavior: .opaque,
                    onTap: remove,
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(start: sp / 2),
                      child: MzTableThemeData.icon(
                        context,
                        .clear,
                        size: 16,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DiagnosticsProperty('details', details));
  }
}
