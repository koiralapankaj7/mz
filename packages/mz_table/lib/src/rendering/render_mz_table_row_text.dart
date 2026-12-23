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

  static bool laysOutSame(MzCellStyle? a, MzCellStyle? b) =>
      a?.textStyle == b?.textStyle &&
      a?.padding == b?.padding &&
      a?.alignment == b?.alignment;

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
    final base = row.textStyle;
    final t = row.theme;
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
      row.role == .data ? row.style?.column?.call(cell.column.id) : null;

  /// Resolves [cell]'s styles for this row, as it lays out.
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
      restyle(cell);
      if (cell.minimized || cell.child != null) continue;
      final style = widgetTextStyle(cell, rowText, states);
      if (cell.text != null &&
          cell.content != null &&
          style != cell.textStyle) {
        final next = _textIn(
          cell,
          cell.content!,
          style,
          cell.width,
          cell.room,
          store: true,
          hasIcon: cell.icon != null,
        );
        cell.text?.paragraph.release();
        cell.restyled?.$2.paragraph.release();
        cell
          ..restyled = null
          ..textStyle = style
          ..text = next;
      }
      if (cell.toggle != null && row.disclosesIn(cell)) {
        cell.toggle?.release();
        cell.toggle = null;
        layoutToggle(cell, style);
      }
      if (cell.icon != null && row.role == .data) {
        if (row.markKey case final key?
            when row.marks!.markedColumns.contains(cell.column.id)) {
          if (row.marks!.iconAt(key, cell.column.id) case final ic?) {
            cell.icon?.release();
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
      .header =>
        column.headerStyle ??
            column.cellStyle ??
            t.headerTheme?.cellStyle ??
            t.headerCellTheme.style,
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
    final saving = row.edits?.saving;
    if (saving != null && saving.contains(column.id)) {
      cell.saving = true;
    }
    final tableCell = row.style?.cell;
    final cellFormat = column.cellFormat;
    final pending = row.edits?.pending;
    final markKey = row.markKey;
    if (tableCell == null &&
        cellFormat == null &&
        pending == null &&
        markKey == null) {
      return style;
    }
    style = _mergeStyle(style, tableCell?.call(column));
    style = _mergeStyle(style, cellFormat?.call(row.index));
    if (pending != null && pending.containsKey(column.id)) {
      style = _mergeStyle(style, _dirtyStyle());
    }
    if (markKey != null && row.marks!.markedColumns.contains(column.id)) {
      final marks = row.marks!;
      style = _mergeStyle(style, marks.formatAt(markKey, column.id));
      if (marks.isDirtyAt(markKey, column.id)) {
        style = _mergeStyle(style, _dirtyStyle());
      }
      cell.flashes = marks.flashesAt(markKey, column.id);
      if (marks.isSavingAt(markKey, column.id)) {
        cell.saving = true;
      }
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
          when row.marks!.markedColumns.contains(column.id)) {
        final marks = row.marks!.textMarksAt(key, column.id);
        if (marks != null && marks.isNotEmpty) {
          return row.marks!.spanOf(text, marks);
        }
      }
    }
    return text;
  }

  /// [textOf] without the marks' find spans: the label, the app row's or
  /// footer's text, a staged value, or the column's content.
  Object? plainTextOf(MzColumn column) {
    if (row.role == .group && row.isLabel(column.id)) {
      return row.label;
    }
    if (row.role != .data) {
      final width = row.solution?.viewportWidth ?? double.infinity;
      return row.cellText?.textOf(row.plan, column, width);
    }
    // The app's staged value, until it writes or drops it.
    if (row.edits?.pending case final pending?
        when pending.containsKey(column.id)) {
      final value = pending[column.id];
      return column.format?.call(value) ?? '${value ?? ''}';
    }
    return mzCellContent(
      column,
      row.index,
      formatsValue: column.paint == null,
      itemIndexOf: row.itemIndex == null ? null : _itemIndexOf,
    );
  }

  int _itemIndexOf(int _) => row.itemIndex!;

  static TextAlign _textAlignOf(double x) =>
      x < -0.5 ? .left : (x > 0.5 ? .right : .center);

  /// Lays out [cell]'s text for a cell of [width] (in a fixed row, [room]
  /// high), returning the height it needs.
  double layoutText(
    MzRowCell cell,
    Object text,
    TextStyle rowText,
    Set<WidgetState> states,
    double width,
    double? room, {
    bool hasIcon = false,
  }) {
    final style = widgetTextStyle(cell, rowText, states);
    final laidOut = _textIn(
      cell,
      text,
      style,
      width,
      room,
      store: true,
      hasIcon: hasIcon,
    );
    cell
      ..textStyle = style
      ..content = text
      ..text = laidOut;
    return laidOut.paragraph.height + laidOut.padding.vertical;
  }

  MzCachedParagraph _layOutCached(
    Object text,
    TextStyle style, {
    required double w,
    required int? lines,
    required bool ellipsis,
    required TextAlign textAlign,
  }) {
    final cut = ellipsis && w.isFinite && lines != null;
    final (c, dir, sc) = (row.textCache, row.textDirection, row.textScaler);
    return switch (text) {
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

  // [text] laid out in [style] for [cell] at [width] (in a fixed row,
  // [room] high), held; when [store] is true, writes `cut` and `shown`
  // directly onto [cell].
  MzRowCellText _textIn(
    MzRowCell cell,
    Object text,
    TextStyle style,
    double width,
    double? room, {
    bool store = false,
    bool hasIcon = false,
  }) {
    final column = cell.column;
    final cellStyle = cell.style;
    final header = row.role == .header;
    final band = row.role == .band;
    final isGroupLabel = row.role == .group && row.isLabel(column.id);
    final labels = row.theme.headerCellTheme;
    var padding = paddingOf(cell);
    final startPad =
        (cell.icon != null || hasIcon
            ? kMzCellIconSize + kMzCellIconGap
            : 0.0) +
        (row.disclosesIn(cell) ? _disclosureLead() : 0.0);
    if (startPad > 0) {
      padding += EdgeInsetsDirectional.only(start: startPad)
          .resolve(row.textDirection);
    }
    final rawAlign =
        (band
                ? Alignment.center
                : header
                ? mzHeaderAlignmentOf(column, labels)
                : isGroupLabel
                ? AlignmentDirectional.centerStart
                : cellStyle?.alignment ?? column.textAlignment)
            .resolve(row.textDirection);
    final align = header && column.headerAlignment == null
        ? Alignment(rawAlign.x, 0)
        : rawAlign;
    final inner = math.max<double>(0, width - padding.horizontal);
    final maxLines = band
        ? (room != null ? 1 : null)
        : header
        ? column.headerMaxLines ?? 1
        : isGroupLabel
        ? 1
        : column.maxLines;
    final ellipsis = band
        ? room != null
        : header ||
              isGroupLabel ||
              column.textOverflow == TextOverflow.ellipsis;
    final shown = switch (text) {
      final String s => s,
      final InlineSpan s => s.toPlainText(includeSemanticsLabels: false),
      _ => throw ArgumentError.value(text, 'text'),
    };
    final textAlign = _textAlignOf(align.x);
    final oneLine =
        maxLines == 1 && ellipsis && inner > 0 && !shown.contains('\n');
    var paragraph = _layOutCached(
      text,
      style,
      w: oneLine ? inner : double.infinity,
      lines: 1,
      ellipsis: ellipsis,
      textAlign: TextAlign.start,
    );
    var fitted = false;
    final wraps = maxLines != 1;
    final breaks = wraps && (text is! String || text.contains('\n'));
    final overflows = paragraph.width > inner || paragraph.exceeded;
    final atStart =
        textAlign ==
        (row.textDirection == .ltr ? TextAlign.left : TextAlign.right);
    if (((overflows || breaks) && inner > 0) &&
        (wraps || ellipsis) &&
        !(oneLine && atStart)) {
      var lines = maxLines;
      if (room != null && wraps && paragraph.height > 0) {
        final fit = math.max(
          1,
          ((room - padding.vertical) / paragraph.height).floor(),
        );
        lines = lines == null ? fit : math.min(lines, fit);
      }
      if (lines != 1 || ellipsis || !atStart) {
        paragraph.discard();
        paragraph = _layOutCached(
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
    var blankEllipsis = false;
    if (ellipsis && paragraph.blank && inner > 0 && shown.trim().isNotEmpty) {
      paragraph.discard();
      // Paint the leading character followed by an ellipsis, start-aligned,
      // instead of unellipsized right-aligned text so a narrow numeric cell
      // never silently clips leading digits and misreads as a smaller number.
      final trimmed = shown.trimLeft();
      final lead = String.fromCharCode(trimmed.runes.first);
      paragraph = _layOutCached(
        '$lead\u2026',
        style,
        w: double.infinity,
        lines: 1,
        ellipsis: false,
        textAlign: TextAlign.start,
      );
      fitted = false;
      blankEllipsis = true;
    }
    paragraph.retain();
    final textWidth = fitted
        ? inner
        : band
        ? math.min(inner, paragraph.paragraph.maxIntrinsicWidth)
        : paragraph.exactWidth;
    if (store) {
      cell
        ..cut =
            blankEllipsis ||
            (fitted || oneLine
                ? paragraph.exceeded
                : paragraph.exceeded || paragraph.width > inner + 0.5)
        ..shown = shown;
    }
    return MzRowCellText(
      paragraph,
      blankEllipsis
          ? padding.left
          : padding.left + (inner - textWidth) * (align.x + 1) / 2,
      padding,
      align.y,
    );
  }

  /// The text [cell] paints in [style]: its layout's, or, for a style of
  /// the cell's own states, the text laid out again in it, as
  /// `RenderParagraph.paint` lays its text out again for the painter it
  /// paints (the row's height does not follow it).
  MzRowCellText? paintedText(MzRowCell cell, TextStyle style) {
    final text = cell.text;
    final content = cell.content;
    if (text == null || content == null || style == cell.textStyle) return text;
    if (cell.restyled case (final restyle, final restyled)
        when restyle == style) {
      return restyled;
    }
    cell.restyled?.$2.paragraph.release();
    final restyled = _textIn(cell, content, style, cell.width, cell.room);
    cell.restyled = (style, restyled);
    return restyled;
  }

  static const EdgeInsets _kTextPadding = EdgeInsets.symmetric(horizontal: 8);

  /// The padding of [cell]'s text: the cell style's, else the theme's (a
  /// band's label has none: it is centered in its cell).
  ///
  /// A column's own [MzColumn.cellStyle] takes the theme's place, padding
  /// included.
  EdgeInsets paddingOf(MzRowCell cell) =>
      (row.role == .group && row.isLabel(cell.column.id)
              ? row.theme.toggleTheme.labelPadding ?? _kTextPadding
              : cell.style?.padding ??
                    switch (row.role) {
                      .band ||
                      .header => row.theme.headerCellTheme.labelPadding,
                      _ when cell.column.cellStyle != null => null,
                      _ => row.theme.cellStyle?.padding,
                    } ??
                    _kTextPadding)
          .resolve(row.textDirection);

  /// The size of the expand / collapse marker.
  double get toggleSize => row.theme.toggleTheme.iconSize ?? kMzCellIconSize;

  double _disclosureLead() {
    final d = row.disclosure!;
    return d.lead + (d.expanded == null ? 0.0 : toggleSize + kMzToggleGap);
  }

  /// Lays out the [RenderMzTableRow.disclosure]'s marker glyph in [cell]
  /// ([text] is the cell's text style, for its color), as [layoutIcon]
  /// lays out a mark's.
  void layoutToggle(MzRowCell cell, TextStyle text) {
    final disclosure = row.disclosure!;
    final data = disclosure.icon;
    if (disclosure.expanded == null || data == null) return;
    final size = toggleSize;
    final padding = paddingOf(cell);
    cell
      ..toggle = _glyph(
        data,
        size,
        row.theme.toggleTheme.iconColor ?? text.color,
      )
      ..toggleMirror = row.rtl && data.matchTextDirection
      ..toggleX = row.rtl
          ? cell.width - padding.right - disclosure.lead - size
          : padding.left + disclosure.lead;
  }

  /// Lays out the glyph of [icon] at the start of [cell] ([width] wide),
  /// in its color or the cell's text color, as `Icon` lays out its
  /// glyph in the icon's font.
  void layoutIcon(
    MzRowCell cell,
    MzCellIcon icon,
    TextStyle text,
    double width,
  ) {
    final data = icon.icon;
    final padding = paddingOf(cell);
    final lead = row.disclosesIn(cell) ? _disclosureLead() : 0.0;
    cell
      ..icon = _glyph(data, kMzCellIconSize, icon.color ?? text.color)
      ..iconMirror = row.rtl && data.matchTextDirection
      ..iconX = row.rtl
          ? width - padding.right - lead - kMzCellIconSize
          : padding.left + lead;
  }

  // The glyph of [data] at [size] in [color] (null: black), held, as
  // `Icon` lays out its glyph in the icon's font.
  MzCachedParagraph _glyph(IconData data, double size, Color? color) =>
      row.textCache.paragraph(
        String.fromCharCode(data.codePoint),
        TextStyle(
          inherit: false,
          color: color ?? const Color(0xFF000000),
          fontSize: size,
          height: 1,
          fontFamily: data.fontFamily,
          package: data.fontPackage,
          fontFamilyFallback: data.fontFamilyFallback,
        ),
        row.textDirection,
        TextScaler.noScaling,
      )..retain();
}
