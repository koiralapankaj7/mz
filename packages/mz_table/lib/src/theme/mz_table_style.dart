/// @docImport 'package:material_ui/material_ui.dart';
/// @docImport 'package:mz_table/src/cells/mz_cell_style.dart';
/// @docImport 'package:mz_table/src/editing/mz_table_editing.dart';
/// @docImport 'package:mz_table/src/rows/mz_row_style.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_style.dart' show MzCellStyleBuilder;
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/rows/mz_row_style.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart'
    show MzTableCellThemeData;

/// Signature for a callback that custom-paints a data cell onto [canvas]
/// within [rect].
///
/// Called at paint time over the cell's background and column divider without
/// building a widget (for widget cells, see [MzColumn.cellBuilder]). Returns
/// `true` if the painter rendered the cell's complete content and the column's
/// default text should be skipped, or `false` to paint the column's text over
/// what was drawn.
///
/// Resolved context values such as text direction, text scale, and text style
/// are provided in [details]. Rows automatically repaint when the table style
/// changes; independent data updates can signal repaints through
/// [MzColumn.repaint].
typedef MzCellPainter = bool Function(
  Canvas canvas,
  Rect rect,
  MzCellPaintDetails details,
);

/// Resolved cell context passed to an [MzCellPainter] during painting.
///
/// Carries the cell's coordinates, active [MzTableStates], and context values
/// resolved once per build so canvas painters can lay out text with
/// [TextPainter] without requiring a [BuildContext].
///
/// See also:
///
///  * [MzCellPainter], which receives these details when painting a cell.
///  * [MzTableStyle.painter], which attaches a cell painter to a table.
@immutable
final class MzCellPaintDetails {
  /// Creates an [MzCellPaintDetails] describing a single cell at paint time.
  const MzCellPaintDetails({
    required this.row,
    required this.column,
    required this.states,
    required this.textDirection,
    required this.textScaler,
    required this.textStyle,
  });

  /// The zero-based index of the cell's data row.
  final int row;

  /// The column definition for the cell being painted.
  final MzColumn column;

  /// The active [WidgetState] and [MzTableState] values for the cell.
  ///
  /// At runtime this set is an [MzTableStates] instance, allowing resolution of
  /// both [WidgetState] and [MzTableState] constraints.
  final Set<WidgetState> states;

  /// The text direction in effect for the table.
  final TextDirection textDirection;

  /// The text scaler in effect for the table.
  final TextScaler textScaler;

  /// The resolved text style for the cell, with any cell-level style merged
  /// over the row's text style.
  final TextStyle textStyle;
}

/// Per-item and per-state visual overrides for an [MzTable] or
/// [MzSliverTable].
///
/// Layers dynamic row styles ([row]), column styles ([column]), cell styles
/// ([cell]), and custom cell painting ([painter]) on top of the ambient
/// [MzTableThemeData].
///
/// ```dart
/// MzTableStyle(
///   row: (index) => MzRowStyle(
///     highlighted: index == activeRow,
///   ),
///   cell: (column) => MzCellStyle(
///     background: WidgetStateProperty.fromMap({
///       MzTableState.rowHovered: const Color(0x0D000000),
///     }),
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzTable.style], which applies this configuration to a table.
///  * [MzTableThemeData], which supplies the default table styling beneath
///    these overrides.
///  * [MzTableState], which defines table-specific interaction states.
@immutable
class MzTableStyle with Diagnosticable {
  /// Creates an [MzTableStyle] with optional row, column, cell, and painter
  /// callbacks.
  const MzTableStyle({this.row, this.column, this.cell, this.painter});

  /// Builder that returns an [MzRowStyle] for the data row at a given index.
  ///
  /// Controls per-row decoration, state overlay layers, text style, mouse
  /// cursor, padding, hover callbacks, enabled state, and highlight state.
  /// Null fields, a `null` return value, or a `null` builder (the default) keep
  /// the ambient [MzTableThemeData] defaults. Rows rebuild when their index or
  /// states change.
  final MzRowStyleBuilder? row;

  /// Builder that returns an [MzColumnStyle] for each visible leaf column.
  ///
  /// Controls column-level highlighting, hover appearance, and pointer enter
  /// and exit callbacks. Defaults to `null`, which applies no per-column style.
  final MzColumnStyleBuilder? column;

  /// Builder that returns an [MzCellStyle] for each column's data cells,
  /// layered over [MzColumn.cellStyle].
  ///
  /// State properties resolve against each cell's [MzTableStates] (including
  /// [WidgetState.focused], [WidgetState.selected], [WidgetState.hovered],
  /// [WidgetState.disabled], [MzTableState.columnHighlighted], and
  /// [MzTableState.rowHovered]), repainting rows on state transitions without
  /// rebuilding widgets. Defaults to `null`.
  final MzCellStyleBuilder? cell;

  /// Callback that custom-paints data cells over their backgrounds.
  ///
  /// Returning `true` suppresses the column's default [MzColumn.text] paint;
  /// returning `false` paints the text on top. Defaults to `null`, which paints
  /// [MzColumn.text] normally.
  final MzCellPainter? painter;

  @override
  bool operator ==(Object other) =>
      other is MzTableStyle &&
      other.row == row &&
      other.column == column &&
      other.cell == cell &&
      other.painter == painter;

  @override
  int get hashCode => Object.hash(row, column, cell, painter);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(ObjectFlagProperty<Function>.has('row', row))
      ..add(ObjectFlagProperty<Function>.has('column', column))
      ..add(ObjectFlagProperty<Function>.has('cell', cell))
      ..add(ObjectFlagProperty<Function>.has('painter', painter));
  }
}

/// Interactive states specific to table rows and cells that extend Flutter's
/// [WidgetState].
///
/// Implements [WidgetStatesConstraint] so values can be used directly as keys
/// in [WidgetStateProperty.fromMap] — alone or combined with `&`, `|`, and `~`
/// — across [MzTableThemeData.rowDecoration], [MzTableCellThemeData.color],
/// [MzTableStyle.row], and [MzTableStyle.cell]. Constraints evaluate against
/// the [MzTableStates] set passed to property resolution.
///
/// ```dart
/// final rowFill = WidgetStateProperty<MzRowDecoration?>.fromMap({
///   MzTableState.editing & ~WidgetState.disabled: const MzRowDecoration(
///     color: Color(0x140066CC),
///   ),
///   MzTableState.highlighted: const MzRowDecoration(
///     color: Color(0x1F0066CC),
///   ),
/// });
/// ```
///
/// See also:
///
///  * [MzTableStates], the state set that carries both [WidgetState] and
///    [MzTableState] values.
///  * [WidgetState], Flutter's built-in interactive widget states.
enum MzTableState implements WidgetStatesConstraint {
  /// A data row marked as highlighted by [MzRowStyle.highlighted].
  highlighted,

  /// A data row with an active row-mode edit session ([MzEditMode.row]).
  editing,

  /// A cell holding an uncommitted staged edit or explicitly marked dirty.
  dirty,

  /// A cell belonging to a column marked as highlighted.
  columnHighlighted,

  /// A cell belonging to the row currently under a mouse pointer, including
  /// disabled cells.
  rowHovered;

  @override
  bool isSatisfiedBy(Set<WidgetState> states) =>
      states is MzTableStates && states.tableStates.contains(this);

  @override
  WidgetStatesConstraint operator &(WidgetStatesConstraint other) =>
      _MzStateOp(this, other, .and);

  @override
  WidgetStatesConstraint operator |(WidgetStatesConstraint other) =>
      _MzStateOp(this, other, .or);

  @override
  WidgetStatesConstraint operator ~() => _MzStateOp(this, null, .not);
}

enum _MzStateOpKind { and, or, not }

@immutable
final class _MzStateOp implements WidgetStatesConstraint {
  const _MzStateOp(this.first, this.second, this.kind);

  final WidgetStatesConstraint first;
  final WidgetStatesConstraint? second;
  final _MzStateOpKind kind;

  @override
  bool isSatisfiedBy(Set<WidgetState> states) => switch (kind) {
    .and => first.isSatisfiedBy(states) && second!.isSatisfiedBy(states),
    .or => first.isSatisfiedBy(states) || second!.isSatisfiedBy(states),
    .not => !first.isSatisfiedBy(states),
  };

  @override
  WidgetStatesConstraint operator &(WidgetStatesConstraint other) =>
      _MzStateOp(this, other, .and);

  @override
  WidgetStatesConstraint operator |(WidgetStatesConstraint other) =>
      _MzStateOp(this, other, .or);

  @override
  WidgetStatesConstraint operator ~() => _MzStateOp(this, null, .not);

  @override
  bool operator ==(Object other) =>
      other is _MzStateOp &&
      (kind, first, second) == (other.kind, other.first, other.second);

  @override
  int get hashCode => Object.hash(kind, first, second);

  @override
  String toString() => switch (kind) {
    .and => '($first & $second)',
    .or => '($first | $second)',
    .not => '~$first',
  };
}

/// An unmodifiable set of [WidgetState] values that also carries
/// [MzTableState] values for resolving table [WidgetStateProperty] instances.
///
/// Extends [UnmodifiableSetView] of [WidgetState] so standard Flutter
/// [WidgetStateProperty] instances can inspect it directly while table-aware
/// constraints such as [MzTableState] check [tableStates].
///
/// ```dart
/// final states = MzTableStates([
///   WidgetState.selected,
///   MzTableState.dirty,
/// ]);
/// final isSelectedAndDirty = states.has(
///   WidgetState.selected & MzTableState.dirty,
/// );
/// ```
///
/// See also:
///
///  * [MzTableState], the table-specific states stored in [tableStates].
///  * [WidgetStatesConstraint], which evaluates predicates against this set.
final class MzTableStates extends UnmodifiableSetView<WidgetState> {
  /// Creates an [MzTableStates] containing the [WidgetState] and [MzTableState]
  /// values from [states].
  ///
  /// Asserts that every element in [states] is either a [WidgetState] or an
  /// [MzTableState].
  factory MzTableStates(Iterable<WidgetStatesConstraint> states) {
    assert(
      states.every((state) => state is WidgetState || state is MzTableState),
      'MzTableStates holds WidgetState and MzTableState values only',
    );
    return MzTableStates._({
      ...states.whereType<WidgetState>(),
    }, Set.unmodifiable({...states.whereType<MzTableState>()}));
  }

  MzTableStates._(super.source, this.tableStates);

  /// An empty [MzTableStates] containing no [WidgetState] or [MzTableState]
  /// values.
  static final none = MzTableStates._(const {}, const {});

  /// The unmodifiable set of active [MzTableState] values.
  final Set<MzTableState> tableStates;

  /// Returns whether this state set satisfies [state].
  ///
  /// Accepts a single [WidgetState], a single [MzTableState], or a compound
  /// [WidgetStatesConstraint] built with `&`, `|`, and `~`.
  bool has(WidgetStatesConstraint state) => state.isSatisfiedBy(this);

  /// Returns a cached singleton [MzTableStates] containing only [state].
  ///
  /// Throws an [ArgumentError] if [state] is neither a single [WidgetState] nor
  /// a single [MzTableState].
  static MzTableStates of(WidgetStatesConstraint state) => switch (state) {
    final WidgetState state => _widget[state.index],
    final MzTableState state => _table[state.index],
    _ => throw ArgumentError.value(state, 'state', 'not a single state'),
  };

  static final _widget = List<MzTableStates>.unmodifiable([
    for (final state in WidgetState.values) MzTableStates([state]),
  ]);

  static final _table = List<MzTableStates>.unmodifiable([
    for (final state in MzTableState.values) MzTableStates([state]),
  ]);
}

/// Resolves only the state-specific overlay values of [property], omitting its
/// resting no-state value.
///
/// Mirrors [DataTable.dataRowColor]: the no-state value serves as the row's
/// base layer, while non-empty state combinations resolve values that differ
/// from [MzTableStates.none] so redundant base fills are not painted twice.
@immutable
@internal
final class MzStateLayers<T> implements WidgetStateProperty<T?> {
  /// Creates an [MzStateLayers] wrapping [property].
  const MzStateLayers(this.property);

  /// Wraps [property] in an [MzStateLayers], or returns `null` if [property] is
  /// `null`.
  static WidgetStateProperty<T?>? of<T>(WidgetStateProperty<T?>? property) =>
      property == null ? null : MzStateLayers(property);

  /// The underlying state property including its resting base value.
  final WidgetStateProperty<T?> property;

  @override
  T? resolve(Set<WidgetState> states) {
    if (states.isEmpty &&
        (states is! MzTableStates || states.tableStates.isEmpty)) {
      return null;
    }
    final value = property.resolve(states);
    return value == property.resolve(MzTableStates.none) ? null : value;
  }

  @override
  bool operator ==(Object other) =>
      other is MzStateLayers<T> && other.property == property;

  @override
  int get hashCode => property.hashCode;
}

/// Layers [over] onto [base] so [over]'s non-null resolved values take
/// precedence in each state.
@immutable
@internal
final class MzStateMerge<T> implements WidgetStateProperty<T?> {
  /// Creates an [MzStateMerge] layering [over] on top of [base].
  const MzStateMerge(this.base, this.over);

  /// Returns an [MzStateMerge] of [base] and [over], or whichever property is
  /// non-null when the other is `null`.
  static WidgetStateProperty<T?>? of<T>(
    WidgetStateProperty<T?>? base,
    WidgetStateProperty<T?>? over,
  ) => base == null || over == null ? over ?? base : MzStateMerge(base, over);

  /// The fallback property consulted when [over] resolves to `null`.
  final WidgetStateProperty<T?> base;

  /// The overriding property whose non-null resolved values take precedence.
  final WidgetStateProperty<T?> over;

  @override
  T? resolve(Set<WidgetState> states) =>
      over.resolve(states) ?? base.resolve(states);

  @override
  bool operator ==(Object other) =>
      other is MzStateMerge<T> && other.base == base && other.over == over;

  @override
  int get hashCode => Object.hash(base, over);
}

/// Merges [over]'s resolved [TextStyle] onto [base]'s resolved [TextStyle] in
/// each state.
@immutable
@internal
final class MzTextStyleMerge implements WidgetStateProperty<TextStyle?> {
  /// Creates an [MzTextStyleMerge] merging [over] onto [base].
  const MzTextStyleMerge(this.base, this.over);

  /// Returns an [MzTextStyleMerge] of [base] and [over], or whichever property
  /// is non-null when the other is `null`.
  static WidgetStateProperty<TextStyle?>? of(
    WidgetStateProperty<TextStyle?>? base,
    WidgetStateProperty<TextStyle?>? over,
  ) => base == null || over == null
      ? over ?? base
      : MzTextStyleMerge(base, over);

  /// The base text style property that [over] merges onto.
  final WidgetStateProperty<TextStyle?> base;

  /// The overriding text style property merged over [base].
  final WidgetStateProperty<TextStyle?> over;

  @override
  TextStyle? resolve(Set<WidgetState> states) {
    final under = base.resolve(states);
    return under?.merge(over.resolve(states)) ?? over.resolve(states);
  }

  @override
  bool operator ==(Object other) =>
      other is MzTextStyleMerge && other.base == base && other.over == over;

  @override
  int get hashCode => Object.hash(base, over);
}

/// Wraps [value] in a [WidgetStatePropertyAll] for every state, or returns
/// `null` when [value] is `null`.
@internal
WidgetStateProperty<T?>? mzAllStates<T>(T? value) =>
    value == null ? null : WidgetStatePropertyAll<T?>(value);
