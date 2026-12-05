/// @docImport 'package:mz_table/src/rows/mz_row_style.dart';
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

/// Paints the data cell of [MzCellPaintDetails.row] in
/// [MzCellPaintDetails.column] into [rect] of [canvas], over the cell's
/// background and column line, and returns whether it painted the cell's
/// content: true paints nothing more, false paints the column's own text
/// over what it drew.
///
/// The `CustomPainter.paint` shape: it runs at paint time, reads the row
/// and column, and builds no widget (a widget cell is the column's
/// [MzColumn.cellBuilder], which returns null for a painted cell, decided
/// in layout as `SliverChildBuilderDelegate`'s builder returning null).
/// The context values (text direction, text scale, the row's text style)
/// come resolved in [MzCellPaintDetails]. A row repaints when the table's
/// style changes; for data that changes on its own, repaint through
/// [MzColumn.repaint].
typedef MzCellPainter = bool Function(
  Canvas canvas,
  Rect rect,
  MzCellPaintDetails details,
);

/// What an [MzCellPainter] paints a data cell with: its row and column,
/// its states, and the context values the table resolved once per build,
/// as `TextPainter` takes a text direction and scaler rather than a
/// `BuildContext`.
@immutable
final class MzCellPaintDetails {
  /// The details of one cell.
  const MzCellPaintDetails({
    required this.row,
    required this.column,
    required this.states,
    required this.textDirection,
    required this.textScaler,
    required this.textStyle,
  });

  /// The cell's row index.
  final int row;

  /// The cell's column.
  final MzColumn column;

  /// The cell's states ([MzTableStates]).
  final Set<WidgetState> states;

  /// The table's text direction.
  final TextDirection textDirection;

  /// The table's text scale.
  final TextScaler textScaler;

  /// The cell's text style: the row's, with the cell style's merged over
  /// it.
  final TextStyle textStyle;
}

/// The looks a table gives its data rows and cells by item and state
/// (`MzTable.style`), over the theme's: each row's look ([row]), each
/// column's ([column]), each cell's ([cell]) and the cells it paints in
/// place of the columns' text ([painter]).
@immutable
class MzTableStyle with Diagnosticable {
  /// Row, column and cell looks; each is optional.
  const MzTableStyle({this.row, this.column, this.cell, this.painter});

  /// The look of the data row at each index ([MzRowStyle]): its
  /// decoration and state layers ([WidgetStateProperty]s over the
  /// theme's), text style, cursor, padding, hover callbacks and whether it
  /// is enabled or highlighted. Null fields, a null result and a null
  /// builder (the default) keep the theme's. A row builds again when its
  /// index or its states change.
  final MzRowStyleBuilder? row;

  /// The look of each shown leaf column ([MzColumnStyle]: a highlight, a
  /// hover look, enter and exit callbacks); none by default.
  final MzColumnStyleBuilder? column;

  /// The look of each column's data cells ([MzCellStyleBuilder]), over
  /// the column's own ([MzColumn.cellStyle]): its properties are resolved
  /// with each cell's states ([MzTableStates]: focused (the cursor's
  /// cell), selected (a range's cell, or its row's), hovered (the cell
  /// under the mouse), disabled (its row's), its column highlighted, its
  /// row hovered, [MzTableState.rowHovered], so a row can have a hover
  /// look), and a state change repaints the row without rebuilding it.
  /// Null for none.
  final MzCellStyleBuilder? cell;

  /// Paints the data cells ([MzCellPainter]): over each cell's background,
  /// in place of the column's text when it returns true; null (the
  /// default) paints [MzColumn.text].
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

/// A state of a table row or cell that Flutter's [WidgetState] has no
/// value for.
///
/// Like a [WidgetState], it is a [WidgetStatesConstraint]: a key of
/// [WidgetStateProperty.fromMap] (alone or combined with `&`, `|` and `~`)
/// in the table's state looks ([MzTableThemeData.rowDecoration],
/// [MzTableCellThemeData.color], [MzTableStyle.row], [MzTableStyle.cell]),
/// satisfied by the [MzTableStates] the table resolves them with.
enum MzTableState implements WidgetStatesConstraint {
  /// A row its style marks highlighted ([MzRowStyle.highlighted]).
  highlighted,

  /// The row a row edit is open in (`MzEditMode.row`).
  editing,

  /// A cell holding a staged value not written yet, or one the app marks
  /// dirty.
  dirty,

  /// A cell of a highlighted column.
  columnHighlighted,

  /// A cell of the row under a mouse pointer; disabled cells too.
  rowHovered;

  @override
  bool isSatisfiedBy(Set<WidgetState> states) =>
      states is MzTableStates && states.tableStates.contains(this);

  /// Combines two [WidgetStatesConstraint] values using logical "and".
  @override
  WidgetStatesConstraint operator &(WidgetStatesConstraint other) =>
      _MzStateOp(this, other, .and);

  /// Combines two [WidgetStatesConstraint] values using logical "or".
  @override
  WidgetStatesConstraint operator |(WidgetStatesConstraint other) =>
      _MzStateOp(this, other, .or);

  /// Applies logical "not" to this [WidgetStatesConstraint].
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

/// The states of a table row or cell: a set of its [WidgetState]s that
/// also holds its [MzTableState]s, so a [WidgetStateProperty] resolves
/// either, as Flutter's own widgets resolve theirs with a
/// `Set<WidgetState>`.
final class MzTableStates extends UnmodifiableSetView<WidgetState> {
  /// The [WidgetState]s and [MzTableState]s of [states].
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

  /// No state.
  static final none = MzTableStates._(const {}, const {});

  /// The [MzTableState]s.
  final Set<MzTableState> tableStates;

  /// Whether these states satisfy [state]: a [WidgetState], an
  /// [MzTableState] or a combination of them.
  bool has(WidgetStatesConstraint state) => state.isSatisfiedBy(this);

  /// [state] alone, made once per state.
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

/// The layers of [property] over its value with no state: its value in a
/// set of states, or null where that is the no-state value (a base
/// painted again adds nothing) or the set is empty. A theme's row
/// decoration is one property, as Flutter's `DataTable.dataRowColor`: its
/// no-state value is the rows' base and its states paint over it.
@immutable
@internal
final class MzStateLayers<T> implements WidgetStateProperty<T?> {
  /// The layers of [property].
  const MzStateLayers(this.property);

  /// The layers of [property]; null for null.
  static WidgetStateProperty<T?>? of<T>(WidgetStateProperty<T?>? property) =>
      property == null ? null : MzStateLayers(property);

  /// The property, with its base.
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

/// Two state properties merged: [over]'s value in each state, else
/// [base]'s (the themes' `merge`).
@immutable
@internal
final class MzStateMerge<T> implements WidgetStateProperty<T?> {
  /// [over] on [base].
  const MzStateMerge(this.base, this.over);

  /// [over] on [base]; either alone when the other is null.
  static WidgetStateProperty<T?>? of<T>(
    WidgetStateProperty<T?>? base,
    WidgetStateProperty<T?>? over,
  ) => base == null || over == null ? over ?? base : MzStateMerge(base, over);

  /// The values under [over]'s.
  final WidgetStateProperty<T?> base;

  /// The values that win where they are not null.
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

/// Two text style properties merged: [over]'s text style merged over
/// [base]'s in each state (the cell and row styles' `merge`).
@immutable
@internal
final class MzTextStyleMerge implements WidgetStateProperty<TextStyle?> {
  /// [over] on [base].
  const MzTextStyleMerge(this.base, this.over);

  /// [over] on [base]; either alone when the other is null.
  static WidgetStateProperty<TextStyle?>? of(
    WidgetStateProperty<TextStyle?>? base,
    WidgetStateProperty<TextStyle?>? over,
  ) => base == null || over == null
      ? over ?? base
      : MzTextStyleMerge(base, over);

  /// The text styles [over]'s merge over.
  final WidgetStateProperty<TextStyle?> base;

  /// The text styles merged over [base]'s.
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

/// [value] in every state, or null for none: a plain look given where a
/// look by state is taken.
@internal
WidgetStateProperty<T?>? mzAllStates<T>(T? value) =>
    value == null ? null : WidgetStatePropertyAll<T?>(value);
