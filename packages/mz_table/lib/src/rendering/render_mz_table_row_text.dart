import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_marks.dart';
import 'package:mz_table/src/cells/mz_cell_style.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/header/mz_header_cell.dart';
import 'package:mz_table/src/rendering/mz_row_cell.dart';
import 'package:mz_table/src/rendering/mz_text_cache.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_style.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

/// The text of a [RenderMzTableRow]'s painted cells: the styles they
/// resolve (the row's text style, each cell's style and look, the
/// marks' formats and a staged value's dirty mark) and their lines, laid
/// out through the table's text cache as `RenderParagraph` lays its text
/// out with its `TextPainter`, with the marks' icon and the row's expand /
/// collapse marker before them.
///
/// The row lays its cells' text out with it in its layout and paints
/// what it laid out ([paintedText] for a style of a cell's own states).
@internal
final class MzRowText {
  /// Creates an [MzRowText] representing the text of [row]'s cells.
  MzRowText(this.row);

  /// The row whose cells these are.
  final RenderMzTableRow row;

  static bool laysOutSame(
    MzCellStyle? a,
    MzCellStyle? b, {
    bool textMetricsOnly = false,
  }) =>
      a?.padding == b?.padding &&
      a?.alignment == b?.alignment &&
      (textMetricsOnly
          ? mzSameStateTextMetrics(a?.textStyle, b?.textStyle)
          : a?.textStyle == b?.textStyle);

  /// The text style a widget cell of [cell] builds in (its
  /// `DefaultTextStyle`), as a painted cell lays out its text: [rowText],
  /// then the cell style's (resolved in this layout).
  TextStyle widgetTextStyle(
    MzRowCell cell,
    TextStyle rowText,
    Set<WidgetState> states,
  ) {
    final s = cell.style;
    final own =
        row.role == .header &&
            cell.column.headerStyle == null &&
            identical(s, cell.column.cellStyle)
        ? null
        : s?.textStyle?.resolve(states);
    return rowText.merge(own);
  }

  /// The base text style of this row's cells.
  TextStyle rowTextStyle(MzRowStyle? rowStyle, Set<WidgetState> states) {
    final (base, t) = (row.scope.textStyle, row.theme);
    final style = switch (row.role) {
      .data || .custom => base.merge(t.rowTextStyle?.resolve(states)),
      .header =>
        base
            .merge(t.headerTheme?.textStyle)
            .merge(
              t.headerCellTheme.labelStyle?.resolve(const MzHeaderCellState()),
            ),
      .band =>
        base.merge(t.headerTheme?.textStyle).merge(t.bandTheme?.textStyle),
      .filter =>
        base.merge(t.headerTheme?.textStyle).merge(t.filterRowTheme?.textStyle),
      .footer => base.merge(t.footerTheme?.textStyle),
      .group => base.merge(t.groupTheme?.textStyle),
      .placeholder => base,
    };
    return style.merge(rowStyle?.textStyle?.resolve(states));
  }

  /// The look of [cell]'s column in a data row (`MzTableStyle.column`).
  MzColumnStyle? columnStyleOf(MzRowCell cell) =>
      row.role == .data ? row.scope.style?.column?.call(cell.column.id) : null;

  /// Resolves [cell]'s styles and enabled state for this row.
  void restyle(MzRowCell cell) => cell
    ..style = cellStyleOf(cell)
    ..columnStyle = columnStyleOf(cell)
    ..enabled = row.cellEnabled(cell);

  /// Re-colors already laid-out painted cells when only paint-only theme
  /// properties (e.g. text or toggle icon colors during `MzAnimatedTableTheme`
  /// transitions) changed while layout geometry stayed identical.
  void recolor(
    List<MzRowCell> cells,
    TextStyle rowText,
    Set<WidgetState> states,
  ) {
    for (final cell in cells) {
      if (cell.minimized || cell.child != null) continue;
      final style = widgetTextStyle(cell, rowText, states);
      if (cell.content != null && style != cell.textStyle) {
        cell.laidOut?.paragraph.release();
        cell.restyled?.$2.paragraph.release();
        cell
          ..restyled = null
          ..textStyle = style
          ..laidOut = null;
      }
      if (cell.toggle != null && row.disclosesIn(cell)) {
        cell.toggle!.release();
        cell.toggle = null;
        layoutToggle(cell, style);
      }
      if (cell.icon != null && row.markKey != null) {
        final (key, marks, id) = (
          row.markKey!,
          row.scope.marks!,
          cell.column.id,
        );
        if (marks.markedColumns.contains(id)) {
          if (marks.iconAt(key, id) case final ic?) {
            cell.icon!.release();
            cell.icon = null;
            layoutIcon(cell, ic, style, cell.width);
          }
        }
      }
    }
  }

  /// The style of [cell] in this row: the column's (or the theme's), the app's
  /// for the column, then the row's own format.
  ///
  /// A band cell takes the style of the column it starts at, and in spanned
  /// bands a group cell has the band line (`MzTableBorder.header`) under it.
  MzCellStyle? cellStyleOf(MzRowCell cell) {
    final column = cell.column;
    final t = row.theme;
    var style = switch (row.role) {
      .header => mzHeaderStyleOf(column, t),
      .band => _mergeStyle(t.bandTheme?.cellStyle, column.cellStyle),
      .filter => _mergeStyle(
        t.headerCellTheme.style,
        t.filterRowTheme?.cellStyle,
      ),
      .footer =>
        _footerCellStyle(column.cellStyle, t.footerTheme?.cellStyle) ??
            t.cellStyle,
      .group => column.cellStyle ?? t.groupTheme?.cellStyle ?? t.cellStyle,
      .data || .custom || .placeholder => column.cellStyle ?? t.cellStyle,
    };
    if (row.role == .band) {
      final line = t.border?.header;
      if (!(row.band?.spanned ?? false) ||
          cell.group == null ||
          line == null ||
          line.style == .none) {
        return style;
      }
      final under = WidgetStatePropertyAll<BoxBorder?>(Border(bottom: line));
      return style?.copyWith(border: under) ?? MzCellStyle(border: under);
    }
    cell
      ..flashes = false
      ..saving = false;
    if (row.role != .data) {
      return _mergeStyle(style, row.cellText?.styleOf(column));
    }
    final (edits, markKey) = (row.edits, row.markKey);
    if (edits?.saving?.contains(column.id) ?? false) cell.saving = true;
    final (tableCell, cellFormat, pending) = (
      row.scope.style?.cell,
      column.cellFormat,
      edits?.pending,
    );
    if (tableCell == null &&
        cellFormat == null &&
        pending == null &&
        markKey == null) {
      return style;
    }
    style = _mergeStyle(
      _mergeStyle(style, tableCell?.call(column)),
      cellFormat?.call(row.index),
    );
    final dirty = pending != null && pending.containsKey(column.id);
    if (dirty) style = _mergeStyle(style, _dirtyStyle());
    if (markKey != null && row.scope.marks!.markedColumns.contains(column.id)) {
      final m = row.scope.marks!;
      style = _mergeStyle(style, m.formatAt(markKey, column.id));
      if (m.isDirtyAt(markKey, column.id)) {
        style = _mergeStyle(style, _dirtyStyle());
      }
      cell
        ..flashes = m.flashesAt(markKey, column.id)
        ..saving = cell.saving || m.isSavingAt(markKey, column.id);
    }
    return style;
  }

  static MzCellStyle? _mergeStyle(MzCellStyle? base, MzCellStyle? over) =>
      over == null ? base : (base?.merge(over) ?? over);

  static EdgeInsetsGeometry _horizontalOnly(EdgeInsetsGeometry padding) =>
      switch (padding) {
        final EdgeInsetsDirectional p => EdgeInsetsDirectional.only(
          start: p.start,
          end: p.end,
        ),
        final EdgeInsets p => EdgeInsets.only(left: p.left, right: p.right),
        final p => p,
      };

  static MzCellStyle? _footerCellStyle(MzCellStyle? col, MzCellStyle? footer) {
    if (footer == null) return col;
    if (col == null) return footer;
    final base = col.padding != null && footer.padding == null
        ? col.copyWith(padding: _horizontalOnly(col.padding!))
        : col;
    return base.merge(footer);
  }

  MzCellStyle? _dirtyStyle() =>
      switch (row.theme.cellTheme.colorFor(MzTableState.dirty)) {
        final color? => MzCellStyle(background: WidgetStatePropertyAll(color)),
        null => null,
      };

  /// The text [column] shows in this row, read by index (a data row), or
  /// given by [RenderMzTableRow.cellText]; null for none.
  Object? textOf(MzColumn column) {
    final text = plainTextOf(column);
    if (text is String) {
      if (row.markKey case final key?
          when row.scope.marks!.markedColumns.contains(column.id)) {
        final m = row.scope.marks!;
        final marks = m.textMarksAt(key, column.id);
        if (marks != null && marks.isNotEmpty) return m.spanOf(text, marks);
      }
    }
    return text;
  }

  /// [textOf] without the marks' find spans: the label, the app row's or
  /// footer's text, a staged value, or the column's content.
  Object? plainTextOf(MzColumn column) {
    if (row.role == .group && row.isLabel(column.id)) return row.raw.label;
    if (row.role != .data) {
      final width = row.solution?.viewportWidth ?? double.infinity;
      return row.cellText?.textOf(row.plan, column, width);
    }
    if (row.edits?.pending case final pending?
        when pending.containsKey(column.id)) {
      final value = pending[column.id];
      return column.format?.call(value) ?? '${value ?? ''}';
    }
    return mzCellContent(
      column,
      row.index,
      formatsValue: column.paint == null,
      itemIndexOf: row.raw.itemIndex == null ? null : _itemIndexOf,
    );
  }

  int _itemIndexOf(int _) => row.raw.itemIndex!;

  /// Resolves [raw] into `(x, y)` in `-1..1` without allocating an `Alignment`.
  (double, double) alignOf(AlignmentGeometry raw) => switch (raw) {
    final Alignment a => (a.x, a.y),
    final AlignmentDirectional a => (row.rtl ? -a.start : a.start, a.y),
    _ => switch (raw.resolve(row.textDirection)) {
      final a => (a.x, a.y),
    },
  };

  /// Has [cell] show [text] (a string or a span) in a row of [rowText] and
  /// [states]; [laidOut] lays it out.
  void show(
    MzRowCell cell,
    Object text,
    TextStyle rowText,
    Set<WidgetState> states,
  ) => cell
    ..content = text
    ..shown = switch (text) {
      final String s => s,
      final InlineSpan s => s.toPlainText(includeSemanticsLabels: false),
      _ => throw ArgumentError.value(text, 'text'),
    }
    ..textStyle = cell.style == null
        ? rowText
        : widgetTextStyle(cell, rowText, states);

  /// The laid-out text of [cell]; null when it shows none.
  ///
  /// Laid out by the first who asks. Only a row that is as high as its texts
  /// asks in its layout; in any other row that is the paint, so the rows
  /// above and below the view, which are laid out but not painted, cost no
  /// text layout.
  MzRowCellText? laidOut(
    MzRowCell cell, {
    bool hasIcon = false,
    MzTextStyleSlot? slot,
  }) => cell.laidOut ??= _contentIn(
    cell,
    cell.textStyle,
    hasIcon: hasIcon,
    slot: slot,
  );

  /// The text [cell] was painted in last, else [laidOut].
  MzRowCellText? lastPainted(MzRowCell cell) =>
      cell.restyled?.$2 ?? laidOut(cell);

  // The texts the engine refused, with the row they were in, by column. The
  // row's cells come and go as it scrolls sideways.
  Map<Object, (int, Object)>? _refused;

  // What [cell] shows, laid out in [style]. A text the engine refuses (half
  // of an emoji, a WidgetSpan) is reported once, as a render object reports
  // what its layout throws, and leaves its cell without a text.
  MzRowCellText? _contentIn(
    MzRowCell cell,
    TextStyle? style, {
    bool hasIcon = false,
    MzTextStyleSlot? slot,
  }) {
    final content = cell.content;
    if (content == null) return null;
    final id = cell.column.id;
    if (_refused?.remove(id) case final refused?
        when refused == (row.index, content)) {
      _refused![id] = refused;
      return null;
    }
    try {
      return _textIn(cell, content, style!, hasIcon: hasIcon, slot: slot);
    } on Object catch (error, stack) {
      (_refused ??= {})[id] = (row.index, content);
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'mz_table',
          context: ErrorDescription(
            'while laying out the text of the ${row.role.name} row '
            '${row.role == .data ? '${row.index}, ' : ''}'
            'column $id',
          ),
        ),
      );
      return null;
    }
  }

  MzCachedParagraph _layOutCached(
    Object text,
    TextStyle style, {
    required double w,
    required int? lines,
    required bool ellipsis,
    required TextAlign textAlign,
    MzTextStyleSlot? slot,
  }) {
    final (cut, c, dir, sc) = (
      ellipsis && w.isFinite && lines != null,
      row.scope.textCache,
      row.textDirection,
      row.scope.textScaler,
    );
    return switch (text) {
      final String s when cut && lines == 1 && textAlign == .start =>
        c.lookUpPlainSlot(
          s,
          slot != null && identical(style, slot.style)
              ? slot
              : c.plainSlotOf(style, dir, sc),
          w,
        ),
      final String s => c.paragraph(
        s,
        style,
        dir,
        sc,
        width: w,
        maxLines: lines,
        ellipsis: cut,
        textAlign: textAlign,
      ),
      final InlineSpan s => c.span(
        s,
        style,
        dir,
        sc,
        width: w,
        maxLines: lines,
        ellipsis: cut,
        textAlign: textAlign,
      ),
      _ => throw ArgumentError.value(text, 'text'),
    };
  }

  // [text] laid out in [style] for [cell], held.
  MzRowCellText _textIn(
    MzRowCell cell,
    Object text,
    TextStyle style, {
    bool hasIcon = false,
    MzTextStyleSlot? slot,
  }) {
    final MzRowCell(:width, :room, :column) = cell;
    final (header, band) = (row.role == .header, row.role == .band);
    final isGroup = row.role == .group && row.isLabel(column.id);
    var pad = paddingOf(cell);
    final lead =
        (cell.icon != null || hasIcon
            ? kMzCellIconSize + kMzCellIconGap
            : 0.0) +
        (row.disclosesIn(cell) ? _disclosureLead() : 0.0);
    if (lead > 0) {
      pad += EdgeInsetsDirectional.only(start: lead).resolve(row.textDirection);
    }
    final (ax, ay) = alignOf(
      band
          ? row.theme.bandTheme?.cellStyle?.alignment ?? Alignment.center
          : header
          ? mzHeaderAlignmentOf(column, row.theme)
          : isGroup
          ? AlignmentDirectional.centerStart
          : cell.style?.alignment ?? column.textAlignment,
    );
    final inner = math.max<double>(0, width - pad.horizontal);
    final maxLines = band
        ? (room != null ? 1 : null)
        : header
        ? column.headerMaxLines ?? 1
        : isGroup
        ? 1
        : column.maxLines;
    final ellipsis = band
        ? room != null
        : header || isGroup || column.textOverflow == .ellipsis;
    final (shown, textAlign) = (
      cell.shown!,
      ax < -0.5
          ? TextAlign.left
          : (ax > 0.5 ? TextAlign.right : TextAlign.center),
    );
    final oneLine =
        maxLines == 1 && ellipsis && inner > 0 && !shown.contains('\n');
    var p = _layOutCached(
      text,
      style,
      w: oneLine ? inner : .infinity,
      lines: 1,
      ellipsis: ellipsis,
      textAlign: .start,
      slot: slot,
    );
    var (fitted, blankCut) = (false, false);
    final wraps = maxLines != 1;
    final atStart = textAlign == (row.rtl ? TextAlign.right : TextAlign.left);
    if (inner > 0 &&
        (wraps || ellipsis) &&
        (p.width > inner ||
            p.exceeded ||
            (wraps && (text is! String || text.contains('\n')))) &&
        (!oneLine || (p.exceeded && !atStart))) {
      var lines = maxLines;
      if (room != null && wraps && p.height > 0) {
        final fit = math.max(1, ((room - pad.vertical) / p.height).floor());
        lines = lines == null ? fit : math.min(lines, fit);
      }
      if (lines != 1 || ellipsis || !atStart) {
        p.discard();
        p = _layOutCached(
          text,
          style,
          w: inner,
          lines: lines,
          ellipsis: ellipsis,
          textAlign: textAlign,
        );
        fitted = true;
      }
    }
    if (ellipsis && p.blank && inner > 0 && shown.trim().isNotEmpty) {
      p.discard();
      p = _layOutCached(
        '${shown.trimLeft().characters.first}\u2026',
        style,
        w: .infinity,
        lines: 1,
        ellipsis: false,
        textAlign: .start,
      );
      fitted = false;
      blankCut = true;
    }
    p.retain();
    final free =
        inner -
        (fitted
            ? inner
            : band
            ? math.min(inner, p.paragraph.maxIntrinsicWidth)
            : p.exactWidth);
    return MzRowCellText(
      p,
      pad.left + free * (free >= 0 ? (ax + 1) / 2 : (row.rtl ? 1 : 0)),
      pad,
      ay,
      cut:
          blankCut ||
          p.exceeded ||
          (!fitted && !oneLine && p.width > inner + 0.5),
    );
  }

  /// The text [cell] paints in [style]: its layout's, or, for a style of
  /// the cell's own states, the text laid out again in it, as
  /// `RenderParagraph.paint` lays its text out again for the painter it
  /// paints (the row's height does not follow it).
  MzRowCellText? paintedText(MzRowCell cell, TextStyle style) {
    if (cell.content == null || style == cell.textStyle) return laidOut(cell);
    if (cell.restyled case (final rs, final t) when rs == style) return t;
    cell.restyled?.$2.paragraph.release();
    cell.restyled = null;
    final t = _contentIn(cell, style);
    if (t != null) cell.restyled = (style, t);
    return t;
  }

  static const EdgeInsets _kTextPadding = EdgeInsets.symmetric(horizontal: 8);

  /// The padding of [cell]'s text: the cell style's, else the theme's (a
  /// band's label has none: it is centered in its cell).
  ///
  /// A column's own [MzColumn.cellStyle] takes the theme's place, padding
  /// included.
  EdgeInsets paddingOf(MzRowCell cell) {
    final p = row.role == .group && row.isLabel(cell.column.id)
        ? row.theme.toggleTheme.labelPadding ?? _kTextPadding
        : cell.style?.padding ??
              switch (row.role) {
                .band || .header => row.theme.headerCellTheme.labelPadding,
                _ when cell.column.cellStyle != null => null,
                _ => row.theme.cellStyle?.padding,
              } ??
              _kTextPadding;
    return p is EdgeInsets ? p : p.resolve(row.textDirection);
  }

  /// The size of the expand / collapse marker.
  double get toggleSize => row.theme.toggleTheme.iconSize ?? kMzCellIconSize;

  double _disclosureLead() {
    final d = row.disclosure!;
    return d.lead + (d.expanded == null ? 0.0 : toggleSize + kMzToggleGap);
  }

  void layoutToggle(MzRowCell cell, TextStyle text) {
    final d = row.disclosure!;
    final data = d.icon;
    if (d.expanded == null || data == null) return;
    final (sz, pad) = (toggleSize, paddingOf(cell));
    cell
      ..toggle = _glyph(data, sz, row.theme.toggleTheme.iconColor ?? text.color)
      ..toggleMirror = row.rtl && data.matchTextDirection
      ..toggleX = row.rtl
          ? cell.width - pad.right - d.lead - sz
          : pad.left + d.lead;
  }

  void layoutIcon(MzRowCell cell, MzCellIcon icon, TextStyle text, double w) {
    final (data, pad) = (icon.icon, paddingOf(cell));
    final lead = row.disclosesIn(cell) ? _disclosureLead() : 0.0;
    cell
      ..cellIcon = icon
      ..icon = _glyph(data, kMzCellIconSize, icon.color ?? text.color)
      ..iconMirror = row.rtl && data.matchTextDirection
      ..iconX = row.rtl
          ? w - pad.right - lead - kMzCellIconSize
          : pad.left + lead;
  }

  MzCachedParagraph _glyph(IconData data, double size, Color? color) =>
      row.scope.textCache.glyph(data, size, color, row.textDirection)..retain();
}
