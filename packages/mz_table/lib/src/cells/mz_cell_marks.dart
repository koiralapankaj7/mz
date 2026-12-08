import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_style.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart'
    show MzCellSavingStyle;
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

/// A range of a cell's text to mark (a find match), `start` included and
/// `end` not, in UTF-16 code units, as a `TextRange`.
@immutable
class MzTextMark {
  /// The range from [start] to [end].
  const MzTextMark(this.start, this.end, {this.current = false})
    : assert(start >= 0 && end >= start, 'a range from start to end');

  /// The first marked code unit.
  final int start;

  /// The code unit after the last marked one.
  final int end;

  /// Whether this is the current match (`MzCellMarks.currentMatchStyle`).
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

/// The extra look of a table's cells from data: conditional formats, find
/// marks, flashes, dirty marks, icons and data bars
/// (`MzSliverTable.cellMarks`).
///
/// A [Listenable] the rows listen to, as a `CustomPainter` takes a
/// `repaint` listenable (rendering/custom_paint.dart): when it notifies,
/// the shown rows (only those of [changedRowKeys] when it names them) lay
/// out and paint again, reading the marks of [markedColumns] by row key
/// (`MzTableDelegate.rowKey`, so rows need keys) and column id. No row
/// builds. A notification also starts the table's flash, which fades the
/// theme's flash colour out of the cells [flashesAt] names over the
/// theme's flash duration.
///
/// The data layer (collection_view, or the app) implements it.
abstract class MzCellMarks implements Listenable {
  /// Const constructor for subclasses.
  const MzCellMarks();

  /// The style of a find match in a cell's text, merged over the cell's.
  static const TextStyle defaultMatchStyle = TextStyle(
    backgroundColor: Color(0x66FFC107),
  );

  /// The style of the current find match.
  static const TextStyle defaultCurrentMatchStyle = TextStyle(
    backgroundColor: Color(0xFFFF9800),
  );

  /// The columns that have any marks; the others are never asked.
  Set<Object> get markedColumns;

  /// The extra look of the cell, merged over its column's
  /// (`MzColumn.cellFormat`); null for none.
  MzCellStyle? formatAt(Object rowKey, Object columnId) => null;

  /// Ranges of the cell's text to mark; null for none.
  List<MzTextMark>? textMarksAt(Object rowKey, Object columnId) => null;

  /// Whether the cell flashes in the flash the last notification started.
  bool flashesAt(Object rowKey, Object columnId) => false;

  /// Whether the cell holds a change not saved yet: it gets the theme's
  /// dirty colour.
  bool isDirtyAt(Object rowKey, Object columnId) => false;

  /// Whether the cell's edit is currently saving: it paints the table's
  /// non-blocking saving indicator (`MzCellSavingStyle` /
  /// `MzTableCellThemeData`) without rebuilding row widgets.
  bool isSavingAt(Object rowKey, Object columnId) => false;

  /// An icon at the start of the cell, before its text (a highlight
  /// rule's); null for none.
  MzCellIcon? iconAt(Object rowKey, Object columnId) => null;

  /// A data bar under the cell's text; null for none.
  MzCellBar? barAt(Object rowKey, Object columnId) => null;

  /// The keys of the rows whose marks the last notification changed (a
  /// find step: the row of the match it left and the one it reached),
  /// read as the rows hear it: only those rows lay out again. Null (the
  /// default): any row's may have.
  Iterable<Object>? get changedRowKeys => null;

  /// The style of [textMarksAt] ranges.
  TextStyle get matchStyle => defaultMatchStyle;

  /// The style of the [MzTextMark.current] range.
  TextStyle get currentMatchStyle => defaultCurrentMatchStyle;

  /// [text] with [marks] in [matchStyle] and [currentMatchStyle], as
  /// `TextEditingController.buildTextSpan` styles its composing range.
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

/// An icon painted at the start of a cell, before its text (a highlight
/// rule's arrow or flag), as an `Icon` paints its glyph.
@immutable
final class MzCellIcon {
  /// [icon] in [color], else in the cell's text colour.
  const MzCellIcon(this.icon, {this.color});

  /// The icon.
  final IconData icon;

  /// Its colour; null takes the cell's text colour.
  final Color? color;

  @override
  bool operator ==(Object other) =>
      other is MzCellIcon && other.icon == icon && other.color == color;

  @override
  int get hashCode => Object.hash(icon, color);
}

/// A bar painted under a cell's text over [fraction] of its width, from its
/// start (a data bar: the cell's value against its column's).
@immutable
final class MzCellBar {
  /// A bar of [fraction] (0 to 1) of the cell's width in [color].
  const MzCellBar(this.fraction, this.color);

  /// How much of the cell's width the bar covers, 0 to 1.
  final double fraction;

  /// The bar's colour.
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

  /// Made with the first cell marks: a table without marks has none.
  AnimationController? _flashController;
  AnimationController? _savingController;
  bool _disableAnimations = false;
  bool _marksActive = false;
  bool _savingFromMarks = false;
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

  /// Callback rows invoke during layout when a cell reports `isSavingAt` while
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

  bool _scanMarksSaving() {
    final marks = widget.cellMarks;
    if (marks == null || marks.markedColumns.isEmpty) return false;
    final delegate = widget.delegate;
    final rowCount = delegate.rowCount;
    if (rowCount == 0) return false;
    final range = savingScanRange;
    final start = range == null ? 0 : range.first.clamp(0, rowCount - 1);
    final end = range == null
        ? (rowCount < 64 ? rowCount - 1 : 63)
        : range.last.clamp(0, rowCount - 1);
    final cols = marks.markedColumns;
    for (var i = start; i <= end; i++) {
      final key = delegate.rowKey(i);
      if (key == null) continue;
      for (final colId in cols) {
        if (marks.isSavingAt(key, colId)) return true;
      }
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
  void syncCellSaving() {
    if (_savingDisabled) {
      _savingFromMarks = false;
      _savingController?.dispose();
      _savingController = null;
      return;
    }
    final period = _resolvedSavingPeriod();
    final hasEditing = _hasEditingSaving;
    final hasMarks = !hasEditing && (_savingFromMarks || _scanMarksSaving());
    final hasActive = hasEditing || hasMarks;
    if (!hasActive || _disableAnimations) {
      _savingFromMarks = false;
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
    _savingFromMarks = true;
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
      if (widget.cellMarks == null) {
        _flashController?.stop();
        _savingFromMarks = false;
      }
    }
  }

  @override
  void dispose() {
    widget.cellMarks?.removeListener(_marksChanged);
    _flashController?.dispose();
    _savingController?.dispose();
    super.dispose();
  }

  /// The marks changed: the flash starts again for the cells they name,
  /// unless the platform asks for reduced motion
  /// (`MediaQueryData.disableAnimations`), where no flash shows.
  void _marksChanged() {
    if (!_marksActive || widget.cellMarks == null) return;
    _savingFromMarks = _scanMarksSaving();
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
