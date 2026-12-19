/// @docImport 'package:mz_table/src/columns/mz_column.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_delegate.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_style.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart'
    show MzCellSavingStyle;
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

/// A UTF-16 character range highlighted inside a cell's text, such as a find
/// match.
///
/// The range is half-open: [start] is inclusive and [end] is exclusive,
/// matching [TextRange].
///
/// See also:
///
///  * [MzCellMarks.textMarksAt], which supplies [MzTextMark] lists per cell.
///  * [MzCellMarks.spanOf], which builds a styled [TextSpan] from marks.
@immutable
class MzTextMark {
  /// Creates an [MzTextMark] spanning `[start, end)`.
  ///
  /// Asserts that `0 <= start <= end`. [current] defaults to `false`.
  const MzTextMark(this.start, this.end, {this.current = false})
    : assert(start >= 0 && end >= start, 'a range from start to end');

  /// The inclusive starting UTF-16 code-unit offset in the cell's text.
  final int start;

  /// The exclusive ending UTF-16 code-unit offset in the cell's text.
  final int end;

  /// Whether this range is the currently focused match, styled with
  /// [MzCellMarks.currentMatchStyle] instead of [MzCellMarks.matchStyle].
  final bool current;

  @override
  bool operator ==(Object other) =>
      other is MzTextMark &&
      other.start == start &&
      other.end == end &&
      other.current == current;

  @override
  int get hashCode => Object.hash(start, end, current);

  @override
  String toString() => 'MzTextMark($start, $end${current ? ', current' : ''})';
}

/// Data-driven visual decorations painted onto table cells without rebuilding
/// row widgets.
///
/// Attached to [MzTable.cellMarks] or [MzSliverTable.cellMarks], an
/// [MzCellMarks] implementation is a [Listenable] observed by visible rows for
/// conditional formatting, find-match highlights, change flashes, dirty
/// markers, asynchronous saving indicators, leading icons, and background data
/// bars.
///
/// When this listenable notifies, visible rows (restricted to [changedRowKeys]
/// when non-null) re-read marks for columns in [markedColumns] keyed by
/// [MzTableDelegate.rowKey] and column identifier, repainting without
/// rebuilding widgets. Each notification also triggers a fade animation over
/// [MzTableCellThemeData.flashDuration] for cells where [flashesAt] returns
/// `true`.
///
/// ```dart
/// class StatusMarks extends MzCellMarks with ChangeNotifier {
///   @override
///   Set<Object> get markedColumns => const {'progress'};
///
///   @override
///   MzCellBar? barAt(Object rowKey, Object columnId) =>
///       const MzCellBar(0.65, Color(0x332196F3));
/// }
/// ```
///
/// See also:
///
///  * [MzTextMark], which highlights character ranges inside cell text.
///  * [MzCellIcon] and [MzCellBar], which add leading icons and background data
///    bars.
///  * [MzTable.cellMarks], where this listenable is attached.
abstract class MzCellMarks implements Listenable {
  /// Creates an [MzCellMarks] for const subclasses.
  const MzCellMarks();

  /// The default [TextStyle] applied to non-current find matches.
  static const TextStyle defaultMatchStyle = TextStyle(
    backgroundColor: Color(0x66FFC107),
  );

  /// The default [TextStyle] applied to the currently focused find match.
  static const TextStyle defaultCurrentMatchStyle = TextStyle(
    backgroundColor: Color(0xFFFF9800),
  );

  /// The set of column identifiers that currently carry any cell marks.
  ///
  /// Columns absent from this set are skipped during row layout and paint.
  Set<Object> get markedColumns;

  /// Returns an optional [MzCellStyle] override for the cell at [rowKey] and
  /// [columnId], merged on top of [MzColumn.cellFormat], or `null` for none.
  MzCellStyle? formatAt(Object rowKey, Object columnId) => null;

  /// Returns the text ranges to highlight in the cell at [rowKey] and
  /// [columnId], or `null` for none.
  List<MzTextMark>? textMarksAt(Object rowKey, Object columnId) => null;

  /// Returns whether the cell at [rowKey] and [columnId] flashes on the most
  /// recent notification.
  bool flashesAt(Object rowKey, Object columnId) => false;

  /// Returns whether the cell at [rowKey] and [columnId] has an unsaved dirty
  /// edit and should display the theme's dirty indicator color.
  bool isDirtyAt(Object rowKey, Object columnId) => false;

  /// Returns whether the cell at [rowKey] and [columnId] has an in-flight
  /// asynchronous save and should paint the table's saving indicator
  /// ([MzCellSavingStyle] or [MzTableCellThemeData.savingPainter]).
  bool isSavingAt(Object rowKey, Object columnId) => false;

  /// Returns an optional [MzCellIcon] painted before the text of the cell at
  /// [rowKey] and [columnId], or `null` for none.
  MzCellIcon? iconAt(Object rowKey, Object columnId) => null;

  /// Returns an optional background [MzCellBar] painted behind the text of the
  /// cell at [rowKey] and [columnId], or `null` for none.
  MzCellBar? barAt(Object rowKey, Object columnId) => null;

  /// The row keys affected by the most recent notification, or `null` if any
  /// visible row may have changed.
  ///
  /// Returning a targeted iterable lets the table re-read only the affected
  /// rows (for example, the previous and next rows when stepping between find
  /// matches).
  Iterable<Object>? get changedRowKeys => null;

  /// The [TextStyle] merged onto non-current [textMarksAt] ranges.
  ///
  /// Defaults to [defaultMatchStyle].
  TextStyle get matchStyle => defaultMatchStyle;

  /// The [TextStyle] merged onto [MzTextMark.current] ranges.
  ///
  /// Defaults to [defaultCurrentMatchStyle].
  TextStyle get currentMatchStyle => defaultCurrentMatchStyle;

  /// Builds a [TextSpan] applying [marks] to [text] using [matchStyle] and
  /// [currentMatchStyle].
  ///
  /// Overlapping or out-of-order ranges in [marks] are sorted and clamped to
  /// `[0, text.length]`, preferring [MzTextMark.current] ranges at equal start
  /// offsets.
  TextSpan spanOf(String text, List<MzTextMark> marks) {
    final sorted = [...marks]
      ..sort(
        (a, b) => a.start != b.start
            ? a.start.compareTo(b.start)
            : (a.current == b.current ? 0 : (a.current ? -1 : 1)),
      );
    final children = <TextSpan>[];
    var at = 0;
    for (final mark in sorted) {
      final start = mark.start.clamp(at, text.length);
      final end = mark.end.clamp(start, text.length);
      if (start > at) children.add(TextSpan(text: text.substring(at, start)));
      if (end > start) {
        final s = mark.current ? currentMatchStyle : matchStyle;
        children.add(TextSpan(text: text.substring(start, end), style: s));
      }
      at = end;
    }
    if (at < text.length) children.add(TextSpan(text: text.substring(at)));
    return TextSpan(children: children);
  }
}

/// An icon painted at the leading edge of a cell before its text.
///
/// Returned by [MzCellMarks.iconAt] for conditional formatting indicators such
/// as status flags or trend arrows.
@immutable
final class MzCellIcon {
  /// Creates an [MzCellIcon] rendering [icon] with an optional [color].
  const MzCellIcon(this.icon, {this.color});

  /// The icon glyph to paint.
  final IconData icon;

  /// The icon color, or `null` to inherit the cell's resolved text color.
  final Color? color;

  @override
  bool operator ==(Object other) =>
      other is MzCellIcon && other.icon == icon && other.color == color;

  @override
  int get hashCode => Object.hash(icon, color);
}

/// A horizontal background data bar painted behind a cell's text.
///
/// Returned by [MzCellMarks.barAt] to visualize a normalized numeric value
/// across [fraction] of the cell's width from its start edge.
@immutable
final class MzCellBar {
  /// Creates an [MzCellBar] spanning [fraction] (`0.0` to `1.0`) of the cell
  /// width in [color].
  const MzCellBar(this.fraction, this.color);

  /// The fraction of the cell width covered by the bar, from `0.0` to `1.0`.
  final double fraction;

  /// The fill color of the data bar.
  final Color color;

  @override
  bool operator ==(Object other) =>
      other is MzCellBar && other.fraction == fraction && other.color == color;

  @override
  int get hashCode => Object.hash(fraction, color);
}

/// The flash of a table's marked cells (`MzSliverTable.cellMarks`), mixed
/// into the table's State as `EditableTextState` mixes in its role parts:
/// started when the marks notify and run for the theme's flash duration;
/// the rows repaint on it.
@internal
mixin MzCellMarksFlash on State<MzSliverTable>, TickerProvider {
  /// The table's theme, which times the flash and saving indicator.
  MzTableThemeData get theme;

  /// Visible row range scanned when [MzSliverTable.cellMarks] notifies so the
  /// shared saving ticker stops immediately once no visible cell is saving.
  ({int first, int last})? get savingScanRange;

  /// Whether this table sliver currently intersects the viewport.
  bool get isSliverVisible => true;

  // Lazily created when cell marks are attached so tables without marks
  // allocate no AnimationController.
  AnimationController? _flashController;
  AnimationController? _savingController;
  bool _disableAnimations = false;
  bool _marksActive = false;
  bool _suppressingSavingTick = false;

  AnimationController get _flash =>
      _flashController ??= AnimationController(vsync: this, value: 1);

  /// The flash the rows repaint on while the table has cell marks.
  Animation<double>? get cellFlash => widget.cellMarks == null ? null : _flash;

  bool get _savingDisabled {
    final painter =
        widget.editing?.savingPainter ?? theme.cellTheme.savingPainter;
    final style =
        widget.editing?.savingStyle ??
        theme.cellTheme.savingStyle ??
        MzCellSavingStyle.line;
    return painter == null && style == MzCellSavingStyle.none;
  }

  bool get _hasEditingSaving {
    final saving = widget.editing?.saving;
    if (saving == null || saving.isEmpty) return false;
    return saving.values.any((cols) => cols.isNotEmpty);
  }

  /// Whether reduced motion suppresses saving-indicator animation.
  bool get savingReducedMotion => _disableAnimations;

  /// Shared saving-indicator animation for rows to repaint on; `null` when
  /// saving visuals are disabled or unused (zero allocation and zero tickers).
  Animation<double>? get cellSaving {
    if (_savingDisabled) return null;
    if (_savingController != null) return _savingController;
    if (widget.cellMarks != null && !_disableAnimations) {
      return _savingController = AnimationController(
        vsync: this,
        duration: _resolvedSavingPeriod(),
      );
    }
    return null;
  }

  /// Callback rows call during layout when a cell reports `isSavingAt` while
  /// the shared saving ticker is idle.
  VoidCallback? get onSavingCellSeen =>
      _savingDisabled || _disableAnimations ? null : _onSavingCellSeen;

  /// Guard suppressing redundant `markNeedsPaint` on synchronous `repeat()`.
  bool Function()? get isSuppressingSavingTick =>
      _savingController == null ? null : _isSuppressingSavingTick;

  bool _isSuppressingSavingTick() => _suppressingSavingTick;

  Duration _resolvedSavingPeriod() {
    final period =
        theme.cellTheme.savingPeriod ?? const Duration(milliseconds: 1200);
    return period > Duration.zero ? period : const Duration(milliseconds: 1200);
  }

  bool _scanMarksSaving({bool useRange = true}) {
    final marks = widget.cellMarks;
    final delegate = widget.delegate;
    final rowCount = delegate.rowCount;
    if (marks == null || marks.markedColumns.isEmpty || rowCount == 0) {
      return false;
    }
    final cols = marks.markedColumns;
    bool hasAt(int i) {
      final key = delegate.rowKey(i);
      return key != null && cols.any((id) => marks.isSavingAt(key, id));
    }

    final range = useRange ? savingScanRange : null;
    final start = range == null ? 0 : range.first.clamp(0, rowCount - 1);
    final end = range == null
        ? (rowCount < 64 ? rowCount - 1 : 63)
        : range.last.clamp(0, rowCount - 1);
    for (var i = start; i <= end; i++) {
      if (hasAt(i)) return true;
    }
    final lead = (widget.pinning?.leadingRowCount ?? 0).clamp(0, rowCount);
    final trail = (widget.pinning?.trailingRowCount ?? 0).clamp(
      0,
      rowCount - lead,
    );
    for (var i = 0; i < lead; i++) {
      if (hasAt(i)) return true;
    }
    for (var i = rowCount - trail; i < rowCount; i++) {
      if (hasAt(i)) return true;
    }
    return false;
  }

  void _startSaving(Duration period) {
    final ctrl = _savingController ??= AnimationController(
      vsync: this,
      duration: period,
    );
    if (ctrl.duration != period) ctrl.duration = period;
    if (!ctrl.isAnimating) {
      _suppressingSavingTick = true;
      try {
        ctrl.repeat();
      } finally {
        _suppressingSavingTick = false;
      }
    }
  }

  /// Synchronizes the single table-level saving [AnimationController] with
  /// current editing/marks saving state, theme period, and reduced motion.
  void syncCellSaving({bool useRange = true}) {
    if (_savingDisabled) {
      _savingController?.dispose();
      _savingController = null;
      return;
    }
    final period = _resolvedSavingPeriod();
    final hasActive = _hasEditingSaving || _scanMarksSaving(useRange: useRange);
    if (!hasActive || _disableAnimations || !isSliverVisible) {
      if (_savingController case final ctrl?) {
        ctrl.stop();
        if (!hasActive && widget.cellMarks == null) {
          ctrl.dispose();
          _savingController = null;
        }
      }
      return;
    }
    _startSaving(period);
  }

  void _onSavingCellSeen() {
    if (!isSliverVisible || !_marksActive) return;
    _startSaving(_resolvedSavingPeriod());
  }

  @override
  void initState() {
    super.initState();
    _marksActive = true;
    widget.cellMarks?.addListener(_marksChanged);
  }

  @override
  void activate() {
    super.activate();
    _marksActive = true;
    syncCellSaving(useRange: false);
  }

  @override
  void deactivate() {
    _marksActive = false;
    _savingController?.stop();
    super.deactivate();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  @override
  void didUpdateWidget(MzSliverTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.cellMarks, oldWidget.cellMarks)) {
      oldWidget.cellMarks?.removeListener(_marksChanged);
      widget.cellMarks?.addListener(_marksChanged);
      if (widget.cellMarks == null) _flashController?.stop();
    }
  }

  @override
  void dispose() {
    widget.cellMarks?.removeListener(_marksChanged);
    _flashController?.dispose();
    _savingController?.dispose();
    super.dispose();
  }

  // Restarts the flash animation for marked cells unless reduced motion is
  // enabled via MediaQueryData.disableAnimations.
  void _marksChanged() {
    if (!_marksActive || widget.cellMarks == null) return;
    syncCellSaving();
    final duration =
        theme.cellTheme.flashDuration ?? const Duration(milliseconds: 600);
    if (_disableAnimations || duration <= Duration.zero) {
      _flash.value = 1;
      return;
    }
    _flash
      ..duration = duration
      ..forward(from: 0);
  }
}
