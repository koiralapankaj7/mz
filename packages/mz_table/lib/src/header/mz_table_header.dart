/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/header/mz_header_cell.dart'
    show MzHeaderPartsBuilder, MzHeaderPartsClip, MzHeaderPartsLabel;
import 'package:mz_table/src/header/mz_header_keys.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_table_intents.dart'
    show MzColumnIntent;
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart'
    show MzTableGroupCellBuilder;
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

/// Builds the widget of [column]'s header cell, or null for the painted
/// label.
typedef MzHeaderCellBuilder = Widget? Function(
  BuildContext context,
  MzColumn column,
);

/// Builds the widget of [group]'s cell in a band of column groups, or null
/// for the group's `MzColumnGroup.headerBuilder`, then its painted label.
typedef MzHeaderGroupCellBuilder = Widget? Function(
  BuildContext context,
  MzColumnGroup group,
);

/// The table's heading row: the columns' labels, as `DataTable`'s heading
/// row (material/data_table.dart) shows its `DataColumn.label`s.
///
/// The labels are painted by the row (`MzColumn.label` in the header
/// cell theme's text style, placed by `MzColumn.headerAlignment`), so a
/// header of plain labels mounts no widget per column; [cellBuilder]
/// gives a column a widget of its own instead.
///
/// Column groups (`MzColumnGroup`) stack bands above the row, laid out as
/// the header cell theme's `MzTableHeaderCellThemeData.bandLayout` says
/// (`MzBandLayout.levels` or `MzBandLayout.spanned`), each band
/// `MzTableThemeData.bandHeight` high; a band cell paints its group's
/// label, or shows [groupCellBuilder]'s widget.
@immutable
class MzTableHeader with Diagnosticable {
  /// A header row.
  const MzTableHeader({
    this.pinned = true,
    this.height,
    this.autoHeight = false,
    this.cellBuilder,
    this.partsBuilder,
    this.groupCellBuilder,
    this.semanticsLabels,
    this.onFoldChanged,
    this.onColumnTap,
    this.onColumnDoubleTap,
    this.onColumnLongPress,
    this.onColumnSecondaryTap,
  }) : assert(
         height == null || (height >= 0 && height < double.infinity),
         'MzTableHeader.height must be null or a finite value >= 0',
       );

  /// Whether the header stays at the top of the viewport as the rows
  /// scroll under it.
  final bool pinned;

  /// The header row's height; null for the theme's
  /// (`MzTableThemeData.headerHeight`).
  final double? height;

  /// Whether the header row grows to fit its tallest label (for
  /// `MzColumn.headerMaxLines` above one), never shorter than [height] or
  /// the theme's header height. With `MzBandLayout.spanned` the bands fit
  /// their tallest group cell too, never shorter than the theme's band
  /// height, and a cell spanning several rows never sizes them. Off by
  /// default: the rows keep their heights.
  final bool autoHeight;

  /// The widget of a column's header cell; null (or a null result) paints
  /// the column's label.
  final MzHeaderCellBuilder? cellBuilder;

  /// Arranges the parts of a column's header cell (its label, sort
  /// indicator, filter marker and menu button, `MzHeaderCellParts`) in a
  /// widget, or returns null for the default cell
  /// (`MzHeaderCellParts.arrange`). Asked for every header cell [cellBuilder]
  /// leaves to the table, so with it each header cell is a widget; a tap
  /// on the cell still sorts.
  final MzHeaderPartsBuilder? partsBuilder;

  /// The widget of a column group's band cell; null (or a null result)
  /// takes the group's `MzColumnGroup.headerBuilder`, then paints its
  /// label.
  final MzHeaderGroupCellBuilder? groupCellBuilder;

  /// The words the header cells say to screen readers (their sort state,
  /// the hint of their tap), over the localizations'
  /// (`MzTableLocalizations.semanticsLabels`): set some, keep the rest.
  final MzTableSemanticsLabels? semanticsLabels;

  /// Called when the user opens or closes a collapsible column group
  /// (`MzColumnGroup.collapsible`) from its band's toggle: a tap, Enter or
  /// Space, a screen reader's tap. As `ExpansionTile.onExpansionChanged`
  /// reports a tile's, it reports what the user asked for; the fold is the
  /// app's (`MzColumnGroup.expanded`, [MzColumnFoldChange.applyTo]), and a
  /// fold the app sets is not reported. No toggle shows without it.
  ///
  /// Only whether it is set counts in [operator ==].
  final ValueChanged<MzColumnFoldChange>? onFoldChanged;

  /// A header cell was tapped; the [MzColumnIntent] it returns says what
  /// the tap does next: [MzColumnIntent.sort] sorts the column (with the
  /// table's sorting), [MzColumnIntent.select] selects it (with a
  /// selection that selects columns, `MzTableSelection.columns`),
  /// [MzColumnIntent.handled] nothing more. Null (or a null result) keeps
  /// the default: a column the table sorts sorts, else a selection that
  /// selects columns selects it. As `DataColumn.onSort` it hears the tap
  /// on the header row's own recognizer.
  ///
  /// The callbacks are read when the user acts, so only whether each is
  /// set counts in [operator ==].
  final MzColumnIntent? Function(MzColumn column)? onColumnTap;

  /// A header cell was double-tapped. Setting it delays a single tap (its
  /// sort) until the double tap timeout, as a `GestureDetector` with
  /// `onDoubleTap` delays its `onTap`.
  final ValueChanged<MzColumn>? onColumnDoubleTap;

  /// A header cell was long-pressed (a finger or a stylus); without it a
  /// hold opens the column menu (with `columnMenu:`).
  final ValueChanged<MzColumn>? onColumnLongPress;

  /// A header cell got a secondary tap at a global position; without it a
  /// right click opens the column menu (with `columnMenu:`).
  final void Function(MzColumn column, Offset globalPosition)?
  onColumnSecondaryTap;

  /// The painted labels of the header cells: each column's
  /// `MzColumn.label`.
  @internal
  static const MzTableRowCellText labels = _MzHeaderLabels();

  /// The band cell builder the table's bands take: [groupCellBuilder],
  /// with a collapsible group's toggle when [onFoldChanged] is set.
  @internal
  MzTableGroupCellBuilder? get bandCellBuilder => onFoldChanged != null
      ? _foldCell
      : groupCellBuilder == null
      ? null
      : (context, group, _) => groupCellBuilder!(context, group);

  /// [group]'s band cell, ending at column [end], with its open / close
  /// toggle at its end when it is collapsible; else the app's cell, or
  /// null for the painted label.
  Widget? _foldCell(BuildContext context, MzColumnGroup group, Object end) {
    final own =
        groupCellBuilder?.call(context, group) ??
        group.headerBuilder?.call(context);
    if (!group.collapsible) return own;
    final name =
        group.label ??
        MzTableLocalizations.of(context)
            .columnGroup(mzLeavesOf(group.children).length);
    final scope = MzTableScope.of(context);
    Widget toggle = _MzFoldToggle(
      group: group,
      name: name,
      expanded: group.expanded,
      // Read from the table's header when the user folds (the header
      // slot keeps its cells while the header is ==).
      onToggle: () => context.mounted
          ? MzTableScope.eventOf(context).table?.header?.onFoldChanged
                ?.call(MzColumnFoldChange(group.id, expanded: !group.expanded))
          : null,
    );
    final resizing = scope.table?.columnResizing;
    final last = scope.plan.columnById(end);
    if (resizing != null && last != null && resizing.resizes(last)) {
      final t = resizing.theme;
      toggle = Padding(
        padding: .directional(end: math.max(t.handleWidth, t.touchHandleWidth)),
        child: toggle,
      );
    }
    return MzHeaderPartsClip(
      child: Row(
        children: [
          Expanded(
            child: MzHeaderPartsLabel(
              child:
                  own ??
                  Padding(
                    padding: const .directional(start: 8, end: 2),
                    child: Center(
                      child: Text(
                        name,
                        maxLines: autoHeight ? null : 1,
                        softWrap: autoHeight,
                        overflow: autoHeight ? .clip : .ellipsis,
                      ),
                    ),
                  ),
            ),
          ),
          toggle,
        ],
      ),
    );
  }

  Object get _fields => (
    pinned,
    height,
    autoHeight,
    cellBuilder == null,
    partsBuilder == null,
    groupCellBuilder == null,
    semanticsLabels,
    onFoldChanged == null,
    onColumnTap == null,
    onColumnDoubleTap == null,
    onColumnLongPress == null,
    onColumnSecondaryTap == null,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableHeader && other._fields == _fields);

  @override
  int get hashCode => _fields.hashCode;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    final a = properties.add;
    a(FlagProperty('pinned', value: pinned, ifFalse: 'scrolls with rows'));
    a(DoubleProperty('height', height, defaultValue: null));
    a(FlagProperty('autoHeight', value: autoHeight, ifTrue: 'auto height'));
    if (semanticsLabels case final s?) {
      a(DiagnosticsProperty('semanticsLabels', s));
    }
    for (final (k, fn) in [
      ('cellBuilder', cellBuilder),
      ('partsBuilder', partsBuilder),
      ('groupCellBuilder', groupCellBuilder),
      ('onFoldChanged', onFoldChanged),
      ('onColumnTap', onColumnTap),
      ('onColumnDoubleTap', onColumnDoubleTap),
      ('onColumnLongPress', onColumnLongPress),
      ('onColumnSecondaryTap', onColumnSecondaryTap),
    ]) {
      a(ObjectFlagProperty<Function>.has(k, fn));
    }
  }
}

/// The user opened or closed a collapsible column group
/// ([MzTableHeader.onFoldChanged]), as `ExpansionTile.onExpansionChanged`
/// reports a tile's.
@immutable
class MzColumnFoldChange {
  /// Group [groupId] is now [expanded], or closed.
  const MzColumnFoldChange(this.groupId, {required this.expanded});

  /// The id of the [MzColumnGroup].
  final Object groupId;

  /// Whether the group is open now.
  final bool expanded;

  /// [columns] with group [groupId]'s [MzColumnGroup.expanded] set to
  /// [expanded]: a pure function. Nodes it does not change stay the same
  /// objects.
  List<MzColumnNode> applyTo(List<MzColumnNode> columns) {
    var changed = false;
    final out = [
      for (final node in columns)
        switch (node) {
          MzColumn() => node,
          MzColumnGroup(:final id, :final children) => () {
            final inner = applyTo(children);
            final fold = id == groupId && node.expanded != expanded;
            if (!fold && identical(inner, children)) return node;
            changed = true;
            return MzColumnGroup(
              id: id,
              label: node.label,
              headerBuilder: node.headerBuilder,
              collapsible: node.collapsible,
              expanded: id == groupId ? expanded : node.expanded,
              children: inner,
            );
          }(),
        },
    ];
    return changed ? out : columns;
  }

  @override
  bool operator ==(Object other) =>
      other is MzColumnFoldChange &&
      other.groupId == groupId &&
      other.expanded == expanded;

  @override
  int get hashCode => Object.hash(groupId, expanded);

  @override
  String toString() => 'MzColumnFoldChange($groupId, $expanded)';
}

/// A collapsible group's open / close toggle in its band: a button for
/// screen readers (its state in the expanded flag, said once) and a stop
/// of the keyboard, which Enter and Space fold, as a button's do. The
/// table's cursor reaches it from the header row (Up,
/// `MzCellPosition.header(level:)`): it then shows the focus ring and has
/// the screen reader's focus.
class _MzFoldToggle extends StatelessWidget {
  const _MzFoldToggle({
    required this.group,
    required this.name,
    required this.expanded,
    required this.onToggle,
  });

  final MzColumnGroup group;
  final String name;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final scope = MzTableScope.of(context);
    final marks = scope.cursorMarks;
    if (marks == null) return _toggle(context, cursor: false);
    return ListenableBuilder(
      listenable: marks.listenable,
      builder: (context, _) {
        final at = marks.cursor.value;
        final col = at?.column;
        return _toggle(
          context,
          cursor:
              at != null &&
              col != null &&
              at.headerLevel > 0 &&
              marks.focused.value &&
              marks.focusMode != .none &&
              mzFoldGroupsOf(
                    scope.plan.columns,
                    col,
                  ).elementAtOrNull(at.headerLevel - 1)?.id ==
                  group.id,
        );
      },
    );
  }

  Widget _toggle(BuildContext context, {required bool cursor}) {
    final theme = MzTableScope.of(context).theme;
    return Semantics(
      container: true,
      button: true,
      focused: cursor ? true : null,
      expanded: expanded,
      label: name,
      onTap: onToggle,
      excludeSemantics: true,
      child: FocusableActionDetector(
        shortcuts: const {
          SingleActivator(.enter): ActivateIntent(),
          SingleActivator(.space): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => onToggle(),
          ),
        },
        child: Builder(
          builder: (context) => DecoratedBox(
            position: .foreground,
            decoration: BoxDecoration(
              border: switch (theme.cellTheme.focusedBorder) {
                final side? when cursor || Focus.of(context).hasPrimaryFocus =>
                  Border.fromBorderSide(side),
                _ => null,
              },
            ),
            child: GestureDetector(
              behavior: .opaque,
              onTap: onToggle,
              child: Padding(
                padding: const .symmetric(horizontal: 4),
                child: MzTableThemeData.icon(
                  context,
                  expanded ? .collapse : .expand,
                  size: theme.toggleTheme.iconSize ?? 16,
                  color: theme.toggleTheme.iconColor,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class _MzHeaderLabels extends MzTableRowCellText {
  const _MzHeaderLabels();

  @override
  String? textOf(MzColumnPlan plan, MzColumn column, double width) =>
      column.label;
}
