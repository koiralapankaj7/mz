/// @docImport 'package:mz_table/src/columns/mz_column_menu.dart';
/// @docImport 'package:mz_table/src/header/mz_header_cell.dart';
/// @docImport 'package:mz_table/src/navigation/mz_cell_cursor.dart';
/// @docImport 'package:mz_table/src/selection/mz_table_selection.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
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

/// Signature for a builder that creates a custom widget for [column]'s header
/// cell.
///
/// Returning `null` falls back to the table's default header label painting.
typedef MzHeaderCellBuilder = Widget? Function(
  BuildContext context,
  MzColumn column,
);

/// Signature for a builder that creates a custom widget for [group]'s band
/// header cell.
///
/// Returning `null` falls back to [MzColumnGroup.headerBuilder], and then to
/// painting [MzColumnGroup.label].
typedef MzHeaderGroupCellBuilder = Widget? Function(
  BuildContext context,
  MzColumnGroup group,
);

/// Configuration for the heading row and column group bands of an [MzTable] or
/// [MzSliverTable].
///
/// By default, header labels are painted directly by the header row using
/// [MzColumn.label], [MzColumn.headerAlignment], and the header text style
/// without mounting a widget per column. Supplying [cellBuilder] replaces
/// individual column header cells with custom widgets, while [partsBuilder]
/// rearranges or wraps the standard header parts ([MzHeaderCellParts]).
///
/// When the column tree contains [MzColumnGroup] nodes, group bands stack above
/// the leaf header row according to [MzTableHeaderCellThemeData.bandLayout]
/// ([MzBandLayout.levels] or [MzBandLayout.spanned]), each band sized by
/// [MzTableThemeData.bandHeight].
///
/// ```dart
/// MzTable(
///   delegate: delegate,
///   columns: columns,
///   header: MzTableHeader(
///     pinned: true,
///     autoHeight: true,
///     onFoldChanged: (change) {
///       setState(() {
///         columns = change.applyTo(columns);
///       });
///     },
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzSliverTable.header], where this configuration is supplied.
///  * [MzHeaderCellParts], the composable parts passed to [partsBuilder].
///  * [MzColumnGroup], which defines grouped header bands above leaf columns.
@immutable
class MzTableHeader with Diagnosticable {
  /// Creates an [MzTableHeader] configuration.
  ///
  /// The [height] argument must be `null` or a finite non-negative value.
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

  /// Whether the header stays pinned at the top of the viewport while rows
  /// scroll underneath.
  ///
  /// Defaults to `true`.
  final bool pinned;

  /// Explicit height of the leaf header row in logical pixels.
  ///
  /// When `null`, falls back to [MzTableThemeData.headerHeight]. Must be finite
  /// and non-negative when provided.
  final double? height;

  /// Whether the header row grows vertically to accommodate multi-line labels.
  ///
  /// Useful when columns configure [MzColumn.headerMaxLines] greater than `1`.
  /// The resulting height is never shorter than [height] or
  /// [MzTableThemeData.headerHeight]. With [MzBandLayout.spanned], group bands
  /// also grow to fit their tallest non-spanning group cell while respecting
  /// [MzTableThemeData.bandHeight]. Defaults to `false`.
  final bool autoHeight;

  /// Builder for a custom widget inside a leaf column's header cell.
  ///
  /// Returning `null` (or leaving this `null`) paints the column's label
  /// directly. Only whether this callback is non-null participates in
  /// [operator ==].
  final MzHeaderCellBuilder? cellBuilder;

  /// Builder that arranges a header cell's standard parts
  /// ([MzHeaderCellParts]) into a custom widget.
  ///
  /// Called for every header cell not replaced by [cellBuilder]; returning
  /// `null` falls back to [MzHeaderCellParts.arrange]. Because each header cell
  /// mounts a widget when this builder is supplied, header interactions such as
  /// tapping to sort remain handled by the surrounding table cell. Only whether
  /// this callback is non-null participates in [operator ==].
  final MzHeaderPartsBuilder? partsBuilder;

  /// Builder for a custom widget inside a column group's band header cell.
  ///
  /// Returning `null` (or leaving this `null`) falls back to
  /// [MzColumnGroup.headerBuilder] and then to painting [MzColumnGroup.label].
  /// Only whether this callback is non-null participates in [operator ==].
  final MzHeaderGroupCellBuilder? groupCellBuilder;

  /// Overrides for the semantic strings announced by header cells (such as sort
  /// state and tap hints).
  ///
  /// Any field left `null` inherits from
  /// [MzTableLocalizations.semanticsLabels].
  final MzTableSemanticsLabels? semanticsLabels;

  /// Callback called when the user toggles a collapsible [MzColumnGroup].
  ///
  /// Triggered by tapping the band's fold toggle, pressing Enter or Space on
  /// it, or activating it through a screen reader. Reports user-initiated
  /// requests only; programmatic updates to [MzColumnGroup.expanded] are not
  /// reported back. When `null`, collapsible groups show no toggle button.
  /// Only whether this callback is non-null participates in [operator ==].
  final ValueChanged<MzColumnFoldChange>? onFoldChanged;

  /// Callback called when a leaf header cell is tapped.
  ///
  /// The returned [MzColumnIntent] determines subsequent handling:
  /// [MzColumnIntent.sort] triggers sorting, [MzColumnIntent.select] selects
  /// the column when [MzTableSelection.columns] is enabled, and
  /// [MzColumnIntent.handled] suppresses default behavior. Returning `null` (or
  /// leaving this `null`) applies the default behavior: sort if sortable,
  /// otherwise select if column selection is enabled. Only whether this
  /// callback is non-null participates in [operator ==].
  final MzColumnIntent? Function(MzColumn column)? onColumnTap;

  /// Callback called when a leaf header cell is double-tapped.
  ///
  /// Providing this callback delays single-tap recognition (such as sorting)
  /// until the double-tap disambiguation timeout elapses. Only whether this
  /// callback is non-null participates in [operator ==].
  final ValueChanged<MzColumn>? onColumnDoubleTap;

  /// Callback called when a leaf header cell is long-pressed by touch or
  /// stylus.
  ///
  /// When `null` and [MzSliverTable.columnMenu] is configured, a long press
  /// opens the column menu instead. Only whether this callback is non-null
  /// participates in [operator ==].
  final ValueChanged<MzColumn>? onColumnLongPress;

  /// Callback called when a leaf header cell receives a secondary tap (right
  /// click) at `globalPosition`.
  ///
  /// When `null` and [MzSliverTable.columnMenu] is configured, a secondary tap
  /// opens the column menu instead. Only whether this callback is non-null
  /// participates in [operator ==].
  final void Function(MzColumn column, Offset globalPosition)?
  onColumnSecondaryTap;

  /// Shared cell-text provider returning [MzColumn.label] for painted header
  /// cells.
  @internal
  static const MzTableRowCellText labels = _MzHeaderLabels();

  /// Effective band cell builder combining [groupCellBuilder] with collapsible
  /// group toggles when [onFoldChanged] is non-null.
  @internal
  MzTableGroupCellBuilder? get bandCellBuilder => onFoldChanged != null
      ? _foldCell
      : groupCellBuilder == null
      ? null
      : (context, group, _) => groupCellBuilder!(context, group);

  // Builds group's band cell (ending at column end) with its fold toggle when
  // group.collapsible is true, or falls back to custom/painted label content.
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
    final theme = scope.theme;
    Widget cell = _MzFoldToggle(
      group: group,
      name: name,
      expanded: group.expanded,
      // Read from the table's header when the user folds (the header
      // slot keeps its cells while the header is ==).
      onToggle: () {
        if (!context.mounted) return;
        final s = MzTableScope.eventOf(context);
        if (!(s.controller?.endEdit() ?? true) || !context.mounted) {
          return;
        }
        s.table?.header?.onFoldChanged?.call(
          MzColumnFoldChange(group.id, expanded: !group.expanded),
        );
      },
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
          Padding(
            padding: const .symmetric(horizontal: 4),
            child: MzTableThemeData.icon(
              context,
              group.expanded ? .collapse : .expand,
              size: theme.toggleTheme.iconSize ?? 16,
              color: theme.toggleTheme.iconColor,
            ),
          ),
        ],
      ),
    );
    final resizing = scope.table?.columnResizing;
    final last = scope.plan.columnById(end);
    if (resizing != null && last != null && resizing.resizes(last)) {
      final t = resizing.theme;
      cell = Padding(
        padding: .directional(end: math.max(t.handleWidth, t.touchHandleWidth)),
        child: cell,
      );
    }
    return MzHeaderPartsClip(child: cell);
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

/// Request reported to [MzTableHeader.onFoldChanged] when the user expands or
/// collapses a collapsible [MzColumnGroup].
///
/// See also:
///
///  * [MzColumnGroup.collapsible], which enables group folding.
///  * [MzColumnGroup.expanded], which stores the group's current fold state.
@immutable
class MzColumnFoldChange {
  /// Creates an [MzColumnFoldChange] setting group [groupId] to [expanded].
  const MzColumnFoldChange(this.groupId, {required this.expanded});

  /// The identifier of the target [MzColumnGroup].
  final Object groupId;

  /// Whether the group is requested to be expanded (`true`) or collapsed
  /// (`false`).
  final bool expanded;

  /// Returns a column tree with the matching [MzColumnGroup]'s
  /// [MzColumnGroup.expanded] state set to [expanded].
  ///
  /// This is a pure transformation: unaffected nodes keep their object
  /// identity, and if no group matches or its state already equals [expanded],
  /// [columns] itself is returned unchanged.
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

// Collapsible group fold toggle rendered in the band header cell. Supports
// pointer taps, keyboard activation (Enter/Space), semantics expanded state,
// and table cursor focus via MzCellPosition.header(level:).
class _MzFoldToggle extends StatelessWidget {
  const _MzFoldToggle({
    required this.group,
    required this.name,
    required this.expanded,
    required this.onToggle,
    required this.child,
  });

  final MzColumnGroup group;
  final String name;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = MzTableScope.of(context);
    final marks = scope.cursorMarks;
    if (marks == null) return _toggle(context, cursor: false, child: child);
    return ListenableBuilder(
      listenable: marks.listenable,
      child: child,
      builder: (context, child) {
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
          child: child!,
        );
      },
    );
  }

  Widget _toggle(
    BuildContext context, {
    required bool cursor,
    required Widget child,
  }) {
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
              child: child,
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
