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
// widget, as DropdownButton: given the table's grouping it shows its
// groupedColumns and reports every change through onGroupingChanged; the
// app groups its rows and builds the panel and the table with the new
// grouping.

/// What a group chip shows ([MzGroupChip]).
@immutable
class MzGroupChipDetails {
  /// Creates group chip details.
  const MzGroupChipDetails({
    required this.column,
    required this.label,
    this.onRemove,
    this.removeTooltip,
  });

  /// The grouped (or dragged) column.
  final MzColumn column;

  /// The column's name ([MzColumn.label]).
  final String label;

  /// Stops grouping by the column; null for drag feedback.
  final VoidCallback? onRemove;

  /// Localized tooltip of the remove action
  /// ([MzTableLocalizations.ungroup]).
  final String? removeTooltip;
}

/// Builds a group panel's chip from [details]
/// (`MzTableSlots.groupChipBuilder`).
typedef MzGroupChipBuilder = Widget Function(
  BuildContext context,
  MzGroupChipDetails details,
);

/// A drop target above (or near) a table for drag-to-group: shows a
/// table's grouped columns as chips (outermost first) and a hint while
/// none is grouped. A header cell dragged onto it (vertically out of the
/// header; a finger after a hold) groups by that column; a chip dragged
/// onto another moves it in the grouping; a chip's remove action
/// ungroups. Keyboard and screen reader users move a chip with Alt+Left
/// and Alt+Right (while the focus is in it) and its move actions.
///
/// A controlled widget, as a `DropdownButton` with `value` and
/// `onChanged`: it shows [grouping]'s `groupedColumns` (the settings the
/// table gets) with the titles of the app's [columns], and reports every
/// change through [grouping]'s `onGroupingChanged`, the callback the
/// table's header reports to. It keeps nothing: the app groups its rows
/// and builds the panel and the table with the new grouping. A header
/// cell drags its column's id to it, as a `Draggable` to a `DragTarget`: the
/// table's header cells are drag sources while the grouping reports.
///
/// Height, fill and hint style come from
/// [MzTableThemeData.groupPanelTheme], the drag-over fill from the hovered
/// [MzTableThemeData.rowDecoration]; the chips are [MzGroupChip]s.
class MzTableGroupPanel extends StatelessWidget {
  /// Creates a group panel for [grouping] over [columns].
  const MzTableGroupPanel({
    required this.columns,
    required this.grouping,
    super.key,
    this.height,
    this.hint,
  });

  /// The app's columns, the ones the table beside the panel gets
  /// (`MzSliverTable.columns`), whose titles the chips show: pass the same
  /// list to both.
  final List<MzColumnNode> columns;

  /// The table's grouping (`MzSliverTable.grouping`): the panel shows its
  /// `groupedColumns` and reports every change through its
  /// `onGroupingChanged` (none: read-only). Give the same settings the
  /// table gets, and rebuild the panel with the new ones.
  final MzTableGrouping grouping;

  /// Panel height; [MzTableThemeData.groupPanelHeight] when null.
  final double? height;

  /// Shown while no column is grouped;
  /// [MzTableLocalizations.groupPanelHint] text when null.
  final Widget? hint;

  /// Whether rows can be grouped by [column] through [grouping]: it
  /// reports, and [column] is no row-number column. A header cell of such
  /// a column is a drag source.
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

  /// Asks for the grouping [next] through `onGroupingChanged`.
  void _set(List<Object> next) {
    if (listEquals(next, _grouped)) return;
    grouping.onGroupingChanged?.call(MzGroupingChange(List.unmodifiable(next)));
  }

  /// Groups by [id] at [index] (last when null), moved there when it is
  /// grouped already.
  void _group(Object id, {int? index}) {
    final next = [..._grouped]..remove(id);
    _set(next..insert((index ?? next.length).clamp(0, next.length), id));
  }

  /// Groups by [moved] at the chip of [target]: after it when [moved] was
  /// before it, so a move to the right lands right of it; before it
  /// otherwise (a header dropped on a chip too).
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

/// A group panel's chip: the column's label in an outlined box, with a
/// remove button when the chip has [MzGroupChipDetails.onRemove]; the
/// `MzTableSlots.groupChipBuilder` in scope builds it when set (Material's
/// `InputChip` under `MzMaterialTableTheme`).
class MzGroupChip extends StatelessWidget {
  /// Creates the chip for [details].
  const MzGroupChip({required this.details, super.key});

  /// The grouped column and callbacks of the chip.
  final MzGroupChipDetails details;

  /// The chip that follows the pointer while [column] is dragged to a
  /// group panel, with the themes at [context] (it shows in the overlay,
  /// as `InheritedTheme.captureAll` carries a menu's).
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
