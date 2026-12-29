import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart'
    show ClipRectLayer, LayerHandle, RenderSliver;
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzTreeGuideRowPainter, MzTreeGuides, MzTreeItemInfo;
import 'package:mz_table/src/cells/mz_cell_style.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/rendering/mz_cell_parent_data.dart';
import 'package:mz_table/src/rendering/mz_cursor_range_marks.dart';
import 'package:mz_table/src/rendering/mz_row_cell.dart';
import 'package:mz_table/src/rendering/mz_text_cache.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_decoration.dart';
import 'package:mz_table/src/rows/mz_row_style.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

/// The painting of a [RenderMzTableRow]: its decorations, row lines and
/// pinned fill, and each painted cell's fills, border, column line, bar,
/// custom paint, text and marks, as `RenderEditable` hands its caret and
/// selection to its painters.
///
/// The row paints its layers and clips and calls these in them; its
/// widget cells paint themselves.
@internal
final class MzRowCellPainter {
  /// Creates an [MzRowCellPainter] representing the painter of [row]'s cells.
  MzRowCellPainter(this.row);

  /// The row it paints.
  final RenderMzTableRow row;

  // Shared paints and path reused across cells to avoid per-cell allocations.
  late final Paint _fill = Paint();
  late final Paint _stroke = Paint()..style = .stroke;
  late final Paint _ghostLayer = Paint()..color = const Color(0x59FFFFFF);
  late final Path _notePath = Path();
  List<LayerHandle<ClipRectLayer>>? _stripClips;
  List<MzColumn>? _passLeaves;
  Map<Object, int>? _passIndex;
  List<(int, int, int, int)>? _passRects;
  (int, int)? _passFill;
  (int, int, int, int)? _passFillPreview;

  /// Pre-resolves mark lookups once for the current row paint pass.
  void beginMarksPass(MzColumnSolution s) {
    final (leaves, marks) = (_passLeaves = row.markLeaves, row.cursorMarks);
    if (leaves == null || marks == null) return endMarksPass();
    final idx = _passIndex = row.leafIndexOf(leaves);
    final rects = _passRects = marks.resolveRects(
      leaves,
      marks.shownRangesFor(s),
      idx,
      s,
    );
    _passFill = marks.fillHandleFromRects(rects);
    _passFillPreview = marks.resolveFillPreview(leaves, idx, s);
  }

  /// Clears transient per-paint mark pass references.
  void endMarksPass() => _passLeaves = _passIndex = _passRects = _passFill =
      _passFillPreview = null;

  /// Column index in the current paint pass's mark leaves, or -1.
  int markIndexOf(Object id) => _passIndex?[id] ?? -1;

  /// Whether the current paint pass has resolved marks to draw.
  bool get hasMarksPass => _passRects != null;

  void _trimStripClips(int keep) {
    final clips = _stripClips;
    if (clips == null) return;
    for (var i = keep; i < clips.length; i++) {
      clips[i].layer = null;
    }
    if (keep == 0) {
      _stripClips = null;
    } else if (keep < clips.length) {
      clips.length = keep;
    }
  }

  /// The shader of the gradient the row's guides last painted with, and its
  /// place, for tests.
  Shader? get debugCachedRestingShader => _restingShader;
  Rect? get debugCachedRestingRect => _restingRect;
  Shader? get debugCachedBranchShader => _branchShader;
  Shader? _restingShader;
  Gradient? _restingGradient;
  Rect? _restingRect;
  bool _restingMirrored = false;
  Shader? _branchShader;
  Gradient? _branchGradient;
  Rect? _branchRect;

  /// Whether any minimized-strip clip layers are currently retained.
  bool get hasStripClips => _stripClips != null;

  /// Releases retained minimized-strip clip layers and cached guide shaders.
  void clearStripClips() {
    _trimStripClips(0);
    clearGuides();
  }

  /// Releases cached tree-guide resting and static-branch shaders.
  void clearGuides() {
    _disposeRestingShader();
    _disposeBranchShader();
  }

  void _disposeRestingShader() {
    _restingShader?.dispose();
    _restingShader = null;
    _restingGradient = null;
    _restingRect = null;
    _restingMirrored = false;
  }

  void _disposeBranchShader() {
    _branchShader?.dispose();
    _branchShader = null;
    _branchGradient = null;
    _branchRect = null;
  }

  Shader? _restingShaderFor(
    Gradient? gradient,
    Rect rect, {
    required bool mirrored,
  }) {
    if (gradient == null || rect.isEmpty) {
      _disposeRestingShader();
      return null;
    }
    if (_restingGradient == gradient &&
        _restingRect == rect &&
        _restingMirrored == mirrored) {
      return _restingShader;
    }
    _disposeRestingShader();
    final shader =
        (mirrored && gradient is LinearGradient
                ? LinearGradient(
                    begin: gradient.end,
                    end: gradient.begin,
                    colors: gradient.colors,
                    stops: gradient.stops,
                    tileMode: gradient.tileMode,
                    transform: gradient.transform,
                  )
                : gradient)
            .createShader(rect);
    _restingGradient = gradient;
    _restingRect = rect;
    _restingMirrored = mirrored;
    return _restingShader = shader;
  }

  Shader? _branchShaderFor(Gradient? gradient, Rect rect) {
    if (gradient == null || rect.isEmpty) {
      _disposeBranchShader();
      return null;
    }
    if (_branchGradient == gradient && _branchRect == rect) {
      return _branchShader;
    }
    _disposeBranchShader();
    final shader = gradient.createShader(rect);
    _branchGradient = gradient;
    _branchRect = rect;
    return _branchShader = shader;
  }

  /// The minimized columns' strips (R17.1): one plain fill
  /// (`MzTablePinThemeData.minimizedFill`) over the row's stripes, lines and
  /// cells, leaving the column line at the strip's end showing, as a `Flex`
  /// paints over its overflow.
  void paintStrips(PaintingContext ctx, Offset off, MzColumnSolution s) {
    if (!row.hasMinimized) return _trimStripClips(0);
    final fill = row.theme.pinTheme.minimizedFill;
    final div = row.theme.border?.column;
    final line = div == null || div.style == .none ? 0.0 : div.width;
    final (w, h) = (row.size.width, row.size.height);
    final (sL, sT) = s.stuckWidths(row.bodyPixels);
    final (pS, pE) = (
      s.leadingPinnedWidth + sL,
      w - s.trailingPinnedWidth - sT,
    );
    var ci = 0;
    for (final cell in row.windowCells) {
      final place = cell.minimized ? row.cellPlaceOf(cell) : null;
      if (place == null) continue;
      final clip = switch (cell.region) {
        .leading || .trailing => Offset.zero & row.size,
        .leadingScrollArea ||
        .trailingScrollArea => row.regionRect(s, cell.region),
        .none =>
          row.rtl
              ? Rect.fromLTRB(w - pE, 0, w - pS, h)
              : Rect.fromLTRB(pS, 0, pE, h),
        _ => row.regionRect(s, .none),
      };
      final cr = Rect.fromLTWH(place.$1, 0, place.$2, h);
      final strip = Rect.fromLTRB(
        cr.left + (row.rtl ? line : 0),
        0,
        cr.right - (row.rtl ? 0 : line),
        h,
      );
      final shown = strip.intersect(clip);
      if (shown.isEmpty) continue;
      if (fill != null) {
        ctx.canvas.drawRect(shown.shift(off), _fill..color = fill);
      }
      if (cell.child case final child?) {
        final clips = _stripClips ??= [];
        if (ci == clips.length) clips.add(LayerHandle<ClipRectLayer>());
        final hnd = clips[ci++];
        final at = cr.topLeft + (child.parentData! as MzCellParentData).offset;
        hnd.layer = ctx.pushClipRect(
          row.needsCompositing,
          off,
          cr.intersect(clip),
          (c, o) => c.paintChild(child, o + at),
          oldLayer: hnd.layer,
        );
      }
    }
    _trimStripClips(ci);
  }

  static void _forEachState(
    Set<WidgetState> states,
    void Function(WidgetStatesConstraint) fn,
  ) {
    states.forEach(fn);
    if (states is MzTableStates) states.tableStates.forEach(fn);
  }

  MzRowDecoration? _baseDecoration(
    MzRowStyle? rowStyle,
    Set<WidgetState> states,
  ) {
    final (t, dec) = (row.theme, row.raw.decoration);
    return switch (row.role) {
      .data || .placeholder =>
        rowStyle?.decoration?.resolve(states) ??
            (row.index.isOdd ? t.stripeDecoration : null) ??
            t.rowBase,
      .header => dec ?? t.headerTheme?.decoration,
      .band => dec ?? t.bandTheme?.decoration ?? t.headerTheme?.decoration,
      .footer => dec ?? t.footerTheme?.decoration,
      .group => dec ?? t.groupTheme?.decoration,
      .filter =>
        dec ?? t.filterRowTheme?.decoration ?? t.headerTheme?.decoration,
      .custom => dec ?? t.rowBase,
    };
  }

  /// Paints the row's decorations in paint order without allocating a list.
  void paintDecorations(
    MzCanvasOf canvas,
    Offset offset,
    MzRowStyle? rowStyle,
    MzTableStates states,
  ) {
    assert((offset & row.size).isFinite, 'paint rect');
    final (role, t) = (row.role, row.theme);
    final isData = role == .data || role == .placeholder;
    if (isData &&
        rowStyle == null &&
        t.rowBase == null &&
        (row.index.isEven || t.stripeDecoration == null) &&
        states.isEmpty &&
        states.tableStates.isEmpty) {
      return;
    }
    void paintOne(MzRowDecoration? dec) {
      if (dec == null) return;
      final r = _scopeRect(offset, dec.scope);
      _paintDecorationIn(
        canvas,
        row.raw.decorationInset == null ? r : r.intersect(row.ownRect(offset)),
        dec,
      );
    }

    paintOne(_baseDecoration(rowStyle, states));
    if (isData) {
      _forEachState(states, (s) => paintOne(t.rowDecorationFor(s)));
      paintOne(rowStyle?.overlay?.resolve(states));
    } else {
      paintOne(_nonDataState(role));
    }
  }

  MzRowDecoration? _nonDataState(MzTableRowRole role) {
    final t = row.theme;
    return role == .group && row.rowFocused
        ? t.rowDecorationFor(WidgetState.focused)
        : role == .custom && row.mouseOver
        ? t.rowDecorationFor(WidgetState.hovered)
        : null;
  }

  static void _drawRect(
    Canvas canvas,
    Rect rect,
    Paint paint,
    BorderRadius? radius,
  ) => radius == null
      ? canvas.drawRect(rect, paint)
      : canvas.drawRRect(radius.toRRect(rect), paint);

  void _paintFill(
    MzCanvasOf canvas,
    Rect rect,
    MzRowDecoration dec, [
    BorderRadius? radius,
  ]) {
    if (dec.gradient == null && dec.color == null) return;
    final shader = dec.gradient?.createShader(
      rect,
      textDirection: row.textDirection,
    );
    final p = _fill
      ..blendMode = dec.blendMode ?? .srcOver
      ..color = dec.color ?? const Color(0xff000000)
      ..shader = shader;
    try {
      _drawRect(canvas(), rect, p, radius);
    } finally {
      p
        ..shader = null
        ..blendMode = .srcOver;
      shader?.dispose();
    }
  }

  void _paintDecorationIn(MzCanvasOf canvas, Rect rect, MzRowDecoration dec) {
    if (rect.isEmpty) return;
    final r = dec.borderRadius?.resolve(row.textDirection);
    _paintFill(canvas, rect, dec, r);
    dec.border?.paint(
      canvas(),
      rect,
      textDirection: row.textDirection,
      borderRadius: dec.border!.isUniform ? r : null,
    );
  }

  Rect _scopeRect(Offset offset, MzRowDecorationScope scope) {
    final s = row.solution!;
    return switch (scope) {
      MzScopeFull() => offset & row.size,
      MzScopeBodyOnly() => row.regionRect(s, .none).shift(offset),
      MzScopeCellRange(:final start, :final end) => () {
        var (left, right) = (double.infinity, double.negativeInfinity);
        final leaves = row.plan.displayLeavesAt(row.size.width);
        for (var i = start; i <= end && i < leaves.length; i++) {
          final id = leaves[i].id;
          final c = MzRowCell(
            leaves[i],
            s.regionOf(id),
            s.widthById[id] ?? 0,
            null,
          );
          if (row.cellPlaceOf(c) case (final l, final w)) {
            left = math.min(left, l);
            right = math.max(right, l + w);
          }
        }
        return left > right
            ? Rect.zero
            : Rect.fromLTRB(left, 0, right, row.size.height).shift(offset);
      }(),
    };
  }

  /// The pinned regions' fill (`MzTablePinThemeData.fill`) over the row's
  /// decoration, so the body slides under the pins.
  void paintPinnedFill(
    Canvas c,
    Offset offset,
    MzColumnSolution s,
    MzTableStates rowStates,
  ) {
    final color = switch (row.role) {
      .header || .band || .filter => null,
      _ => row.theme.pinTheme.fill,
    };
    if (color == null) return;
    final (p, w, h) = (_fill..color = color, row.size.width, row.size.height);
    final tints =
        row.role == .data &&
        (rowStates.isNotEmpty || rowStates.tableStates.isNotEmpty);
    for (final (x, bw) in [
      (row.rtl ? w - s.leadingPinnedWidth : 0.0, s.leadingPinnedWidth),
      (row.rtl ? 0.0 : w - s.trailingPinnedWidth, s.trailingPinnedWidth),
    ]) {
      if (bw <= 0) continue;
      final r = Rect.fromLTWH(offset.dx + x, offset.dy, bw, h);
      c.drawRect(r, p);
      if (tints) _paintRowStateTints(c, r, rowStates);
    }
  }

  /// What the row draws of [cell] in [rect]: its fills, border, column
  /// line, bar, custom paint and text (the row paints its widget and marks
  /// over them).
  void paintCell(
    MzCanvasOf canvas,
    Offset offset,
    Rect rect,
    MzRowCell cell,
    Set<WidgetState> rowStates,
  ) {
    final at = _passIndex?[cell.column.id] ?? -1;
    final marks = at < 0 || row.cursorMarks == null
        ? null
        : row.marksOn(cell, rowStates, _passLeaves, _passRects, at: at);
    final states = marks?.states ?? row.cellStatesOf(cell, rowStates);
    final dragged =
        row.plan.preview?.value?.draggedId == cell.column.id &&
        (row.role == .data || row.role == .header);
    final dragMode = dragged ? row.dragSourceMode : null;
    _paintBehindCell(canvas, offset, rect, cell, rowStates);
    if (dragMode == .ghost) {
      final accent =
          row.theme.tokens?.colors.primary ?? const Color(0xff1565c0);
      canvas().drawRect(rect, _fill..color = accent.withValues(alpha: 0.06));
    }
    _paintCellFills(
      canvas,
      rect,
      cell,
      states,
      mark: marks == null
          ? null
          : marks.cursorHere
          ? row.cursorMarks?.focusColor
          : marks.selectedHere
          ? row.cursorMarks?.selectedColor
          : null,
    );
    if (cell.style case final style?) {
      _paintCellBorder(canvas, rect, style, states);
    }
    if (row.theme.border?.column != null ||
        cell.column.divider != null ||
        cell.ids.isNotEmpty) {
      _paintColLineAt(canvas(), rect, offset, cell);
    }
    _paintEditableBox(canvas, rect, cell, states);
    _paintBar(canvas, rect, cell);
    if (dragMode == .hidden) return;
    final ghosting = dragMode == .ghost;
    if (ghosting) canvas().saveLayer(rect, _ghostLayer);
    _paintContent(canvas, offset, rect, cell, states);
    if (ghosting) canvas().restore();
  }

  // What lies under the cell's own fill.
  void _paintBehindCell(
    MzCanvasOf canvas,
    Offset offset,
    Rect rect,
    MzRowCell cell,
    Set<WidgetState> rowStates,
  ) {
    // A scrolled-past cell stuck over the body covers what slides under it
    // (at its own place it is a body cell like the others), while preserving
    // header/band/filter/footer decorations, zebra stripes, and row state
    // tints.
    if (mzIsScrolledPast(cell.region) && row.isStuck(cell.column.id)) {
      _paintStuckBackdrop(canvas, offset, rect, rowStates);
    }
    // A cell merged over rows fills over the row's decorations, under its
    // own style and the marks (MzTableCellThemeData.rowSpanColor), then
    // re-applies active row state tints (selected, highlighted, hovered,
    // pressed, editing) so interactive feedback stays visible on spanned cells.
    if (cell.joinsUp || cell.joinsDown) {
      if (row.theme.cellTheme.rowSpanColor case final fill?) {
        canvas().drawRect(rect, _fill..color = fill);
      }
      _paintRowStateTints(canvas(), rect, rowStates);
    }
    // Column highlight paints under cell backgrounds, borders, selection, and
    // custom painters so cell-level styling remains visible over it.
    if (row.role == .data) _paintColumnHighlight(canvas, rect, cell);
  }

  // The fills of the cell: its style's, its flash, and [mark], the one of
  // the table's focus or selection on it.
  void _paintCellFills(
    MzCanvasOf canvas,
    Rect rect,
    MzRowCell cell,
    Set<WidgetState> states, {
    required Color? mark,
  }) {
    var flash = row.flashing;
    final style = cell.style;
    final background = style?.background;
    if (style != null && style.paints) {
      _paintGradient(canvas, rect, style);
      if (background != null) {
        final color = background.resolve(states);
        // The flash goes over the cell's resting fill (a format, a dirty
        // mark) and under its state look (hover, focus, selection).
        if (flash && color != background.resolve(MzTableStates.none)) {
          _paintFlash(canvas(), rect, cell);
          flash = false;
        }
        if (color != null) {
          _drawRect(canvas(), rect, _fill..color = color, style.borderRadius);
        }
      }
    }
    if (flash) _paintFlash(canvas(), rect, cell);
    // The mark's fill, unless the cell's style answers for that state
    // (resolves a background there), as `DataRow.color` hides `DataTable`'s.
    if (mark != null && background?.resolve(states) == null) {
      canvas().drawRect(rect, _fill..color = mark);
    }
  }

  void _paintGradient(MzCanvasOf canvas, Rect rect, MzCellStyle style) {
    if (style.gradient case final g?) {
      final shader = g.createShader(rect, textDirection: row.textDirection);
      final p = _fill
        ..color = const Color(0xff000000)
        ..shader = shader;
      try {
        _drawRect(canvas(), rect, p, style.borderRadius);
      } finally {
        p.shader = null;
        shader.dispose();
      }
    }
  }

  void _paintCellBorder(
    MzCanvasOf canvas,
    Rect rect,
    MzCellStyle style,
    Set<WidgetState> states,
  ) {
    if (style.border?.resolve(states) case final b?) {
      b.paint(
        canvas(),
        rect,
        borderRadius: b.isUniform ? style.borderRadius : null,
        textDirection: row.textDirection,
      );
    }
  }

  void _paintEditableBox(
    MzCanvasOf canvas,
    Rect rect,
    MzRowCell cell,
    Set<WidgetState> states,
  ) {
    final (theme, id) = (row.theme.cellTheme, cell.column.id);
    final style = theme.editableCellStyle;
    if (style == null ||
        !style.paints ||
        !row.isEditableCell(cell) ||
        row.showsEditor(id)) {
      return;
    }
    final box = (theme.editableCellInset ?? const EdgeInsets.all(4))
        .resolve(row.textDirection)
        .deflateRect(rect);
    if (box.isEmpty) return;
    _paintGradient(canvas, box, style);
    if (style.background?.resolve(states) case final color?) {
      _drawRect(canvas(), box, _fill..color = color, style.borderRadius);
    }
    _paintCellBorder(canvas, box, style, states);
  }

  void _paintBar(MzCanvasOf canvas, Rect rect, MzRowCell cell) {
    final bar = cell.bar;
    if (bar == null || bar.fraction <= 0) return;
    final inner = kMzCellBarInset.deflateRect(rect);
    if (inner.isEmpty) return;
    final w = inner.width * bar.fraction.clamp(0, 1);
    canvas().drawRect(
      .fromLTWH(
        row.rtl ? inner.right - w : inner.left,
        inner.top,
        w,
        inner.height,
      ),
      _fill..color = bar.color,
    );
  }

  // What the cell holds: the app's paint, its text, and the glyphs and marks
  // beside it.
  void _paintContent(
    MzCanvasOf canvas,
    Offset offset,
    Rect rect,
    MzRowCell cell,
    Set<WidgetState> states,
  ) {
    // The text style of the cell's own states (as `MzRowText.show` resolves
    // the row's): the text is laid out again for it.
    final textStyle =
        identical(states, row.laidOutStates) || cell.style?.textStyle == null
        ? cell.textStyle
        : row.texts.widgetTextStyle(cell, row.baseTextStyle, states);
    final guides = row.disclosesIn(cell) ? row.treeGuides?.paintOrder : null;
    if (guides == .behindItems) paintTreeGuides(canvas(), offset, rect, cell);
    if (row.role == .placeholder) _paintSkeleton(canvas(), rect, cell);
    if (!_paintCustom(canvas, rect, cell, states, textStyle)) {
      _paintText(canvas, offset, rect, cell, textStyle);
    }
    if (cell.icon case final icon?) {
      _paintGlyph(canvas(), rect, icon, cell.iconX, cell.iconMirror);
    }
    final isPainted = cell.child == null;
    if (guides == .aboveItems && isPainted) {
      paintTreeGuides(canvas(), offset, rect, cell);
    }
    // Guides above a widget cell are painted after it, and its toggle after
    // them ([paintToggleGlyph]).
    if (cell.toggle case final toggle?
        when guides != .aboveItems || isPainted) {
      _paintGlyph(canvas(), rect, toggle, cell.toggleX, cell.toggleMirror);
    }
    if (!isPainted) return;
    if (cell.note != null && !cell.joinsUp) paintNoteMarker(canvas, rect);
    if (row.edits?.errors?[cell.column.id] case final result?) {
      paintValidation(canvas(), rect, result);
    }
    if (cell.saving && !row.showsEditor(cell.column.id)) {
      paintSaving(canvas(), rect);
    }
  }

  // The app's own paint of the cell. True when it stands for the text.
  bool _paintCustom(
    MzCanvasOf canvas,
    Rect rect,
    MzRowCell cell,
    Set<WidgetState> states,
    TextStyle? textStyle,
  ) {
    if (row.role == .data ||
        row.role == .group && cell.column.id == row.raw.checkboxColumn) {
      cell.column.paint?.call(canvas(), rect, row.index);
    }
    final painter = row.role == .data ? row.scope.style?.painter : null;
    return painter != null &&
        painter(
          canvas(),
          rect,
          MzCellPaintDetails(
            row: row.index,
            column: cell.column,
            states: states,
            textDirection: row.textDirection,
            textScaler: row.scope.textScaler,
            textStyle: textStyle ?? row.scope.textStyle,
          ),
        );
  }

  void _paintText(
    MzCanvasOf canvas,
    Offset offset,
    Rect rect,
    MzRowCell cell,
    TextStyle? textStyle,
  ) {
    // A cell continuing the one above shows its run's value once, above.
    // For sticky/center row-span alignments, RenderMzTableNode paints one
    // unified label across the full visible merged span height.
    if (cell.child != null || cell.joinsUp) return;
    if (cell.joinsDown && row.theme.cellTheme.rowSpanAlignment != .top) return;
    final text = textStyle == null || identical(textStyle, cell.textStyle)
        ? row.texts.laidOut(cell)
        : row.texts.paintedText(cell, textStyle);
    if (text == null) return;
    final paragraph = text.paragraph;
    var at = rect.topLeft + text.at(rect.height);
    if (row.role == .band && cell.group != null && row.solution != null) {
      // The title of a group wider than its region stays in the middle of
      // the part that shows.
      final clip = row.regionRect(row.solution!, cell.region).shift(offset);
      if (clip.width > 0 && rect.width > clip.width) {
        final shift = (clip.left - rect.left).clamp(
          0.0,
          rect.width - clip.width,
        );
        final width = paragraph.boxed
            ? math.min(paragraph.width, paragraph.paragraph.maxIntrinsicWidth)
            : paragraph.layoutWidth;
        at = Offset(rect.left + shift + (clip.width - width) / 2, at.dy);
      }
    }
    paintParagraph(
      canvas(),
      paragraph,
      rect.left,
      rect.top,
      rect.width,
      rect.height,
      at.dx,
      at.dy,
    );
  }

  /// Paints [p] at `(ax, ay)`, clipping to `(l, t, w, h)` only when it spills.
  static void paintParagraph(
    Canvas c,
    MzCachedParagraph p,
    double l,
    double t,
    double w,
    double h,
    double ax,
    double ay,
  ) {
    final clips =
        ax < l ||
        ax + p.width > l + w + 0.5 ||
        ay < t ||
        ay + p.height > t + h + 0.5;
    if (clips) {
      c
        ..save()
        ..clipRect(.fromLTWH(l, t, w, h));
    }
    p.paint(c, Offset(ax, ay));
    if (clips) c.restore();
  }

  /// Paints [toggle] above widget-cell tree guides.
  void paintToggleGlyph(
    Canvas c,
    Rect r,
    MzCachedParagraph toggle,
    MzRowCell cell,
  ) => _paintGlyph(c, r, toggle, cell.toggleX, cell.toggleMirror);

  /// Paints tree connector lines inside [cell]'s clipped bounds when
  /// [RenderMzTableRow.treeGuides] is active and [cell] holds disclosure.
  void paintTreeGuides(
    Canvas canvas,
    Offset offset,
    Rect rect,
    MzRowCell cell,
  ) {
    final guides = row.treeGuides;
    if (guides == null || row.role != .data || !row.disclosesIn(cell)) {
      row.inGlowingBranch = false;
      return clearGuides();
    }
    final isCustom = guides.painter != null;
    final info = row.treeInfoAt(row.index);
    if (info == null ||
        (!isCustom &&
            guides.style != .thread &&
            info.depth <= 0 &&
            !info.connectsToNext)) {
      row.inGlowingBranch = false;
      return clearGuides();
    }
    final pad = row.texts.paddingOf(cell);
    final gutter = Rect.fromLTRB(
      rect.left + (row.rtl ? 0 : pad.left),
      rect.top,
      rect.right - (row.rtl ? pad.right : 0),
      rect.bottom,
    );
    if (gutter.isEmpty) return;
    final (indent, hl) = (row.resolvedTreeIndent, guides.highlight);
    final progress = hl == null
        ? 0.0
        : row.scope.savingReducedMotion
        ? 1.0
        : hl.curve.transform(row.scope.treeGuideGlow?.value ?? 0);
    final hover = row.scope.treeGuideHover;
    final table = row.scope.table;
    final itemCount = table?.delegate.rowCount ?? (row.index + 1);
    final anchorX = guides.anchorX ?? row.texts.toggleSize * 0.5;
    final cache = table != null
        ? (row.scope.textCache.treeGuides ??= MzTableGuideCache())
        : null;
    final MzTreeGuideRowPainter painter;
    MzTreeGuideRowPainter? oneShot;
    if (cache != null) {
      MzTreeItemInfo? delegateTreeInfoAt(int rowIndex) {
        final d = table!.delegate;
        return rowIndex >= 0 && rowIndex < d.rowCount
            ? d.treeAt(rowIndex)?.toTreeItemInfo()
            : null;
      }

      painter = cache.prepare(
        guides: guides,
        rowIndex: row.index,
        itemCount: itemCount,
        treeInfoAt: delegateTreeInfoAt,
        hoveredIndex: hover?.index,
        hoveredLevel: hover?.level,
        hoveredSpan: hover?.span,
        activeSpan: row.scope.activeGuideSpan,
        glowProgress: progress,
        indent: indent,
        anchorX: anchorX,
        textDirection: row.textDirection,
      )..moveTo(row.index, info);
    } else {
      oneShot = painter = MzTreeGuideRowPainter()
        ..start(
          guides,
          first: row.index,
          last: row.index,
          itemCount: itemCount,
          treeInfoAt: row.treeInfoAt,
          hoveredIndex: hover?.index,
          hoveredLevel: hover?.level,
          hoveredSpan: hover?.span,
          activeSpan: row.scope.activeGuideSpan,
          glowProgress: progress,
          indent: indent,
          anchorX: anchorX,
          textDirection: row.textDirection,
        )
        ..moveTo(row.index, info);
    }
    if (painter.alwaysGlows) row.scope.onConditionalGuideGlow?.call();
    row.inGlowingBranch = painter.isGlowing;
    final place = isCustom ? rect : Offset.zero & rect.size;
    final (branch, lineRect, anchorRatio) = _branchOf(painter, place, cache);
    canvas.save();
    if (!isCustom) canvas.translate(rect.left, rect.top);
    if (isCustom || guides.startIndent + info.depth * indent > gutter.width) {
      canvas.clipRect(place);
    }
    Shader? activeShader;
    Shader? glowShader;
    Shader? restingShader;
    try {
      final band = isCustom || guides.gradient != null
          ? _continuousGradientBand(place, itemCount)
          : null;
      if (!isCustom) {
        restingShader = _restingShaderFor(
          guides.gradient,
          band?.rect ?? .zero,
          mirrored: band?.mirrored ?? false,
        );
        final active = painter.hasActiveGuide || painter.alwaysGlows;
        final hovered = painter.isInHoveredBranch;
        if (active || hovered) {
          final lineHl =
              painter.alwaysGlows ||
                  ((active ? hl?.traceOnActive : hl?.traceOnHover) ?? false)
              ? hl
              : null;
          final activeGrad =
              (active ? guides.activeGradient : guides.hoverGradient) ??
              lineHl?.gradient;
          activeShader = _branchShaderFor(activeGrad, lineRect);
          final glowActive = painter.followsActiveBranch || painter.alwaysGlows;
          if (hl != null &&
              (glowActive || (hovered && hl.traceOnHover)) &&
              (hl.glowWidth == null || hl.glowWidth! > 0) &&
              (hl.glowGradient != null ||
                  (painter.isGlowing &&
                      (hl.blurRadius > 0 || hl.glowWidth != null)))) {
            glowShader = MzTreeGuides.buildBranchShaders(
              branchBounds: branch,
              highlight: hl.gradient == null ? hl : hl.copyWith(gradient: null),
              glowProgress: progress,
              anchorRatio: anchorRatio,
              axis: .vertical,
              baseColor:
                  (glowActive ? guides.activeColor : guides.hoverColor) ??
                  guides.restingColor,
            ).glowShader;
          }
        } else {
          _disposeBranchShader();
        }
      } else {
        clearGuides();
      }
      painter.paint(
        canvas,
        place,
        gutterRect: gutter.shift(place.topLeft - rect.topLeft),
        branchRect: branch,
        gradientRect: band?.rect ?? place,
        glowAnchorRatio: anchorRatio,
        restingShader: restingShader,
        activeShader: activeShader,
        glowShader: glowShader,
      );
    } finally {
      glowShader?.dispose();
      oneShot?.dispose();
      canvas.restore();
    }
  }

  (Rect, Rect, double) _branchOf(
    MzTreeGuideRowPainter painter,
    Rect place,
    MzTableGuideCache? cache,
  ) {
    final (span, target) = painter.followsActiveBranch
        ? (painter.activeSpan, row.treeGuides?.activeIndex)
        : painter.alwaysGlows
        ? (null, null)
        : painter.isInHoveredBranch
        ? (painter.hoveredSpan, row.scope.treeGuideHover?.index)
        : painter.isInActiveBranch
        ? (painter.activeSpan, row.treeGuides?.activeIndex)
        : (null, null);
    final lineSpan = painter.hasActiveGuide
        ? painter.activeSpan
        : !painter.alwaysGlows && painter.isInHoveredBranch
        ? painter.hoveredSpan
        : null;
    Rect bounds((int, int)? s) {
      if (s == null) return place;
      final (ext, h) = (row.scope.table?.itemExtentBuilder, place.height);
      double sum(int a, int b) => cache != null
          ? cache.extentSum(ext: ext, span: s, from: a, to: b, fallback: h)
          : (b <= a ? 0 : (b - a) * h);
      return .fromLTRB(
        place.left,
        place.top - sum(s.$1, row.index),
        place.right,
        place.bottom + sum(row.index + 1, s.$2 + 1),
      );
    }

    final branch = bounds(span);
    return (
      branch,
      lineSpan == span ? branch : bounds(lineSpan),
      span == null || target == null || span.$2 <= span.$1
          ? 0.5
          : (target - span.$1 + 0.5) / (span.$2 - span.$1 + 1),
    );
  }

  ({Rect rect, bool mirrored}) _continuousGradientBand(Rect r, int itemCount) {
    double? band;
    for (
      var (n, up) = (row as RenderObject, row.parent);
      up != null;
      n = up, up = up.parent
    ) {
      if (up is! RenderSliver) continue;
      if (up.childScrollOffset(n) != null) {
        final p = up.constraints.viewportMainAxisExtent;
        band = p.isFinite && p > 0 ? p : 600.0;
      }
      break;
    }
    if (band == null || r.height <= 0) return (rect: r, mirrored: false);
    final total = itemCount * r.height;
    if (total <= band && total > 0) {
      final top = r.top - row.index * r.height;
      return (
        rect: .fromLTRB(r.left, top, r.right, top + total),
        mirrored: false,
      );
    }
    final pos = math.max<double>(0, row.index * r.height);
    final tile = pos ~/ band;
    final top = r.top - (pos - tile * band);
    return (
      rect: .fromLTRB(r.left, top, r.right, top + band),
      mirrored: tile.isOdd,
    );
  }

  void _paintGlyph(
    Canvas c,
    Rect clip,
    MzCachedParagraph g,
    double dx,
    bool mirror,
  ) {
    final at = Offset(clip.left + dx, clip.center.dy - g.height / 2);
    final over =
        at.dx < clip.left ||
        at.dx + g.width > clip.right + 0.5 ||
        at.dy < clip.top ||
        at.dy + g.height > clip.bottom + 0.5;
    if (!mirror && !over) return g.paint(c, at);
    c.save();
    if (over) c.clipRect(clip);
    if (mirror) {
      c
        ..translate(at.dx + g.width, at.dy)
        ..scale(-1, 1);
      g.paint(c, .zero);
    } else {
      g.paint(c, at);
    }
    c.restore();
  }

  void _paintSkeleton(Canvas c, Rect rect, MzRowCell cell) {
    final color = row.theme.cellTheme.placeholderColor;
    final inner = row.texts.paddingOf(cell).deflateRect(rect);
    if (color == null || inner.isEmpty) return;
    final frac =
        0.45 + (row.index * 31 + cell.column.id.hashCode).abs() % 40 / 100;
    final ax = row.texts.alignOf(cell.column.textAlignment).$1;
    final (h, w) = (
      math.min<double>(10, inner.height * 0.4),
      inner.width * frac,
    );
    c.drawRRect(
      .fromRectAndRadius(
        .fromLTWH(
          inner.left + (inner.width - w) * (ax + 1) / 2,
          inner.center.dy - h / 2,
          w,
          h,
        ),
        .circular(h / 2),
      ),
      _fill..color = color,
    );
  }

  /// Paints the validation severity border around [rect] for [result].
  void paintValidation(Canvas c, Rect rect, MzValidation result) {
    final cells = row.theme.cellTheme;
    final color = switch (result.severity) {
      .error => cells.errorColor,
      .warning => cells.warningColor,
      .info => cells.infoColor,
    };
    if (color != null && rect.width >= 2 && rect.height >= 2) {
      c.drawRect(
        rect.deflate(1),
        _stroke
          ..color = color
          ..strokeWidth = 1.5,
      );
    }
  }

  /// Paints the non-blocking saving indicator inside [rect] according to the
  /// active `MzTableEditing` / `MzTableCellThemeData` saving configuration.
  void paintSaving(Canvas canvas, Rect rect) {
    if (rect.width <= 2 || rect.height <= 2) return;
    final (cells, edits) = (row.theme.cellTheme, row.edits);
    final custom = edits?.savingPainter ?? cells.savingPainter;
    final style = edits?.savingStyle ?? cells.savingStyle ?? .line;
    final color = cells.savingColor ?? const Color(0xFF000000);
    final rm = row.scope.savingReducedMotion;
    final p = rm ? 0.0 : (row.scope.saving?.value ?? 0.0);
    if (custom != null) {
      return custom(canvas, rect, p, color, row.textDirection);
    }
    Rect box(double fb) {
      final r = rect.deflate(
        math.min<double>(4, math.min(rect.width, rect.height) * 0.15),
      );
      final d = math.min(cells.savingSize ?? fb, math.min(r.width, r.height));
      return (cells.savingAlignment ?? AlignmentDirectional.topEnd)
          .resolve(row.textDirection)
          .inscribe(.square(d), r);
    }

    switch (style) {
      case .none:
        return;
      case .line:
        final t = math.min(cells.savingThickness ?? 2.0, rect.height);
        final y =
            (cells.savingAlignment ?? Alignment.bottomCenter)
                    .resolve(row.textDirection)
                    .y <
                0
            ? rect.top
            : rect.bottom - t;
        canvas.drawRect(
          .fromLTWH(rect.left, y, rect.width, t),
          _fill..color = color.withValues(alpha: rm ? 0.45 : 0.16),
        );
        if (rm) return;
        final bw = rect.width * 0.35;
        final s = row.rtl
            ? rect.right - p * (rect.width + bw)
            : rect.left - bw + p * (rect.width + bw);
        final (l, r) = (
          s.clamp(rect.left, rect.right),
          (s + bw).clamp(rect.left, rect.right),
        );
        if (r > l) {
          canvas.drawRect(.fromLTRB(l, y, r, y + t), _fill..color = color);
        }
      case .shimmer:
        if (rm) {
          return canvas.drawRect(
            rect,
            _fill..color = color.withValues(alpha: 0.10),
          );
        }
        final c = row.rtl ? 1.5 - p * 2.0 : -0.5 + p * 2.0;
        final z = color.withValues(alpha: 0);
        final sh = LinearGradient(
          begin: Alignment(c - 0.5, 0),
          end: Alignment(c + 0.5, 0),
          colors: [z, color.withValues(alpha: 0.18), z],
        ).createShader(rect);
        try {
          canvas.drawRect(rect, _fill..shader = sh);
        } finally {
          _fill.shader = null;
          sh.dispose();
        }
      case .spinner:
        final b = box(12);
        final tr = _stroke
          ..color = color.withValues(alpha: 0.2)
          ..strokeWidth = math.min(cells.savingThickness ?? 2.0, b.width * 0.4)
          ..strokeCap = .round;
        canvas
          ..drawOval(b, tr)
          ..drawArc(
            b,
            (rm ? 0 : p * math.pi * 2) - math.pi / 2,
            math.pi * 1.35,
            false,
            tr..color = color,
          );
        _stroke.strokeCap = .butt;
      case .dot:
        final a = rm
            ? 0.75
            : 0.35 + 0.65 * (0.5 - 0.5 * math.cos(p * math.pi * 2));
        canvas.drawOval(box(6), _fill..color = color.withValues(alpha: a));
    }
  }

  void _paintEdges(
    Canvas c,
    Rect r,
    BorderSide s, {
    bool top = true,
    bool bottom = true,
    bool left = true,
    bool right = true,
    bool dashed = false,
  }) {
    if (s.style == .none || s.width <= 0) return;
    final p = _stroke
      ..color = s.color
      ..strokeWidth = s.width;
    final (out, m) = (s.strokeOutset, (s.strokeInset - s.strokeOutset) / 2);
    if (!dashed && top && bottom && left && right) {
      return c.drawRect(r.deflate(m), p);
    }
    final (l, t, ri, b) = (
      r.left - out,
      r.top - out,
      r.right + out,
      r.bottom + out,
    );
    void seg(double x1, double y1, double x2, double y2) {
      if (!dashed) return c.drawLine(Offset(x1, y1), Offset(x2, y2), p);
      final (dx, dy) = (x2 - x1, y2 - y1);
      final tot = math.sqrt(dx * dx + dy * dy);
      if (tot <= 0) return;
      for (var d = 0.0; d < tot; d += 7) {
        final e = math.min(d + 4, tot);
        c.drawLine(
          Offset(x1 + dx * d / tot, y1 + dy * d / tot),
          Offset(x1 + dx * e / tot, y1 + dy * e / tot),
          p,
        );
      }
    }

    if (top) seg(l, r.top + m, ri, r.top + m);
    if (bottom) seg(l, r.bottom - m, ri, r.bottom - m);
    if (left) seg(r.left + m, t, r.left + m, b);
    if (right) seg(r.right - m, t, r.right - m, b);
  }

  /// The range's outline along the edges of the cell at place [at] in
  /// [rect], and the focused cell's ring, over the cell's content.
  void paintMarks(
    Canvas canvas,
    Rect rect,
    MzCursorRangeMarks marks,
    int at,
    int end, {
    required bool cursorHere,
  }) {
    final ring = marks.focusRing;
    if (row.role == .header) {
      if (cursorHere && ring != null) _paintEdges(canvas, rect, ring);
      return;
    }
    if (_passFillPreview case (final r0, final r1, final c0, final c1)
        when row.index >= r0 && row.index <= r1 && end >= c0 && at <= c1) {
      if (marks.fillHandleColor ?? marks.rangeBorder?.color case final acc?) {
        if (!row.isRowEnabled ||
            !marks.isSelectedIn(
              row.index,
              at,
              _passLeaves!,
              _passRects!,
              end: end,
            )) {
          canvas.drawRect(
            rect,
            _fill..color = marks.selectedColor ?? acc.withValues(alpha: 0.14),
          );
        }
        final (t, b, ld, tr) = (
          row.index == r0,
          row.index == r1,
          at <= c0,
          end >= c1,
        );
        if (t || b || ld || tr) {
          _paintEdges(
            canvas,
            rect,
            BorderSide(color: acc, width: 1.5),
            top: t,
            bottom: b,
            left: row.rtl ? tr : ld,
            right: row.rtl ? ld : tr,
            dashed: true,
          );
        }
      }
    }
    if (marks.rangeBorder case final side? when side.width > 0) {
      final e = marks.rangeEdgesIn(row.index, at, _passRects!, end: end);
      if (e.top || e.bottom || e.left || e.right) {
        _paintEdges(
          canvas,
          rect,
          side,
          top: e.top,
          bottom: e.bottom,
          left: row.rtl ? e.right : e.left,
          right: row.rtl ? e.left : e.right,
        );
      }
    }
    if (cursorHere && ring != null) _paintEdges(canvas, rect, ring);
    if (marks.fillHandleColor case final color?) {
      if (_passFill case (final hRow, final place)
          when hRow == row.index && place >= at && place <= end) {
        const s = MzCursorRangeMarks.fillHandleSize;
        canvas.drawRect(
          .fromLTWH(
            row.rtl ? rect.left : rect.right - s,
            rect.bottom - s,
            s,
            s,
          ),
          _fill..color = color,
        );
      }
    }
  }

  // The highlight of [cell]'s column (`MzTableStyle.column`) over its
  // background: the style's decoration, else the theme's
  // `highlightedColumnDecoration`, else a faint tint of the text color.
  void _paintColumnHighlight(MzCanvasOf canvas, Rect rect, MzRowCell cell) {
    final style = cell.columnStyle;
    if (style == null) return;
    final res = style.decoration?.resolve(
      row.hoveredTableColumn == cell.column.id
          ? const {WidgetState.hovered}
          : const {},
    );
    if (!style.highlighted && res == null) return;
    final dec =
        res ??
        row.theme.cellTheme.highlightedColumnDecoration ??
        MzRowDecoration(
          color:
              ((cell.textStyle ?? row.scope.textStyle).color ??
                      const Color(0xff000000))
                  .withValues(alpha: 0.08),
        );
    final w = cell.ids.length > 1
        ? row.solution?.widthById[cell.column.id]
        : null;
    _paintDecorationIn(
      canvas,
      w != null && w < rect.width
          ? .fromLTWH(
              row.rtl ? rect.right - w : rect.left,
              rect.top,
              w,
              rect.height,
            )
          : rect,
      dec,
    );
  }

  /// Paints a cell's note corner triangle inside [rect].
  void paintNoteMarker(MzCanvasOf canvas, Rect rect) {
    final color = row.theme.cellTheme.noteMarkerColor;
    final side = color == null
        ? 0.0
        : math.min<double>(6, math.min(rect.width, rect.height));
    if (side <= 0) return;
    final x = row.rtl ? rect.left : rect.right;
    _notePath
      ..reset()
      ..moveTo(x, rect.top)
      ..lineTo(x + (row.rtl ? side : -side), rect.top)
      ..lineTo(x, rect.top + side)
      ..close();
    canvas().drawPath(_notePath, _fill..color = color!);
  }

  void _paintFlash(Canvas canvas, Rect rect, MzRowCell cell) {
    final (t, key, id) = (
      row.scope.flash?.value ?? 1,
      row.markKey,
      cell.column.id,
    );
    if (t >= 1 ||
        key == null ||
        !row.scope.marks!.markedColumns.contains(id) ||
        !row.scope.marks!.flashesAt(key, id)) {
      return;
    }
    final c = row.theme.cellTheme.flashColor ?? const Color(0x3D2196F3);
    canvas.drawRect(rect, _fill..color = c.withValues(alpha: c.a * (1 - t)));
  }

  void _drawVLine(Canvas c, double x, double top, double bot, BorderSide s) =>
      c.drawLine(
        Offset(x, top),
        Offset(x, bot),
        _stroke
          ..color = s.color
          ..strokeWidth = s.width,
      );

  void _paintColLineAt(Canvas c, Rect r, Offset offset, MzRowCell cell) {
    final b = row.theme.border;
    final last = cell.ids.isEmpty
        ? cell.column
        : row.plan.columnById(cell.ids.last) ?? cell.column;
    final side = last.divider ?? b?.column;
    if (side == null || side.style == .none || r.width <= 0) return;
    final (s, rtl) = (row.solution!, row.rtl);
    final half = side.width / 2;
    if (!(b?.columnAtRegionEnds ?? true) && s.regionEndIds.contains(last.id)) {
      if (cell.region == .trailingScrollArea &&
          s.trailingPinnedWidth > s.trailingScrollAreaWidth) {
        final a = row.regionRect(s, .trailingScrollArea);
        _drawVLine(
          c,
          offset.dx + (rtl ? a.left + half : a.right - half),
          r.top,
          r.bottom,
          side,
        );
      }
      if (!(b?.columnBeforeGap ?? false) || _gapAfter(s, last.id) <= 0.5) {
        return;
      }
    }
    final edge = (rtl ? r.left : r.right) - offset.dx;
    if (!(b?.outerColumns ?? false) &&
        (rtl ? edge <= 0.5 : edge >= row.size.width - 0.5)) {
      return;
    }
    _drawVLine(c, rtl ? r.left + half : r.right - half, r.top, r.bottom, side);
  }

  // The blank space a region leaves after its last column [id]
  // (`MzTableBorder.columnBeforeGap`): decided from widths only, so it
  // holds at every scroll offset (a region whose columns overflow it
  // scrolls them at most up to its edge). Plain pins are as wide as
  // their columns.
  static double _gapAfter(MzColumnSolution s, Object id) {
    if (s.leadingScrollAreaIds.contains(id)) {
      return s.leadingScrollAreaWidth - s.leadingScrollAreaContentWidth;
    }
    if (s.trailingScrollAreaIds.contains(id)) {
      return s.trailingScrollAreaWidth - s.trailingScrollAreaContentWidth;
    }
    if (s.pinById[id] case .leading || .trailing) return 0;
    return s.viewportWidth -
        s.leadingPinnedWidth -
        s.trailingPinnedWidth -
        s.bodyContentWidth;
  }

  void _paintDecorationFill(
    MzCanvasOf canvas,
    Offset offset,
    Rect rect,
    MzRowDecoration? dec,
  ) {
    if (dec == null) return;
    final target = dec.scope is MzScopeFull
        ? rect
        : rect.intersect(_scopeRect(offset, dec.scope));
    if (!target.isEmpty) _paintFill(canvas, target, dec);
  }

  // Paints the opaque backing, row decoration fill, and active row state
  // tints for a stuck scrolled-past cell so it occludes sliding cells without
  // overwriting header decorations, stripes, or selection/hover tints.
  void _paintStuckBackdrop(
    MzCanvasOf canvas,
    Offset offset,
    Rect rect,
    Set<WidgetState> rowStates,
  ) {
    final (role, t, rs) = (row.role, row.theme, row.rowStyle);
    canvas().drawRect(
      rect,
      _fill..color = t.opaqueFill(t.tokens ?? MzTableTokens.fallback),
    );
    _paintDecorationFill(canvas, offset, rect, _baseDecoration(rs, rowStates));
    if (role != .header && role != .band && role != .filter) {
      if (t.pinTheme.fill case final f?) {
        canvas().drawRect(rect, _fill..color = f);
      }
    }
    if (role == .data || role == .placeholder) {
      if (rowStates.isNotEmpty ||
          (rowStates is MzTableStates && rowStates.tableStates.isNotEmpty)) {
        _paintRowStateTints(canvas(), rect, rowStates);
      }
      _paintDecorationFill(
        canvas,
        offset,
        rect,
        rs?.overlay?.resolve(rowStates),
      );
    } else {
      _paintDecorationFill(canvas, offset, rect, _nonDataState(role));
    }
  }

  void _paintRowStateTints(Canvas canvas, Rect rect, Set<WidgetState> states) =>
      _forEachState(states, (s) {
        if (row.theme.rowDecorationFor(s)?.color case final c?) {
          canvas.drawRect(rect, _fill..color = c);
        }
      });

  /// Covers the row lines inside a cell merged over rows, so the run
  /// reads as one cell, line included; in its region's clip.
  void paintRunJoins(
    MzCanvasOf canvasOf,
    Offset offset,
    MzColumnSolution s,
    MzTableStates rowStates,
  ) {
    final (b, fill) = (row.theme.border, row.theme.cellTheme.rowSpanColor);
    if (b == null || fill == null || row.geometry == null) return;
    final (top, bot, marks, selColor) = (
      row.raw.lines?.top ?? b.rowTop,
      row.raw.lines?.bottom ?? b.row,
      row.cursorMarks,
      row.theme.cellTheme.colorFor(WidgetState.selected),
    );
    for (final cell in row.windowCells) {
      if (!cell.joinsUp && !cell.joinsDown) continue;
      final rect = row.cellRect(offset, cell);
      if (rect == null) continue;
      final c = canvasOf()..save();
      if (cell.region != .leading && cell.region != .trailing) {
        c.clipRect(row.clipOf(s, cell.region).shift(offset));
      }
      final at = marks != null && _passRects != null && selColor != null
          ? (_passIndex?[cell.column.id] ?? -1)
          : -1;
      final sel =
          at >= 0 &&
          !rowStates.contains(WidgetState.disabled) &&
          marks!.isSelectedIn(
            row.index,
            at,
            _passLeaves!,
            _passRects!,
            end: row.lastPlaceOf(cell, at),
          );
      void cover(double y, double h) {
        final strip = Rect.fromLTWH(rect.left, y, rect.width, h);
        c.drawRect(strip, _fill..color = fill);
        _paintRowStateTints(c, strip, rowStates);
        if (sel) c.drawRect(strip, _fill..color = selColor!);
      }

      if (cell.joinsUp && top != null) cover(rect.top, top.width);
      if (cell.joinsDown && bot != null) {
        cover(rect.bottom - bot.width, bot.width);
      }
      c.restore();
    }
  }

  void paintRowLinesDirect(Canvas canvas, Offset offset) {
    final b = row.theme.border;
    if (b == null) return;
    final lines = row.raw.lines;
    var (top, bottom) = switch (row.role) {
      .data || .group when lines != null => (lines.top, lines.bottom),
      .data || .group when b.skipFirst => (row.index == 0 ? null : b.row, null),
      .data || .placeholder => (b.rowTop, b.row),
      .custom => (null, null),
      .group => (b.groupTop ?? b.rowTop, b.group ?? b.row),
      .header => ((row.band?.index ?? 0) > 0 ? null : b.headerTop, b.header),
      .band => (
        row.band?.index == 0 ? b.headerTop : null,
        (row.band?.spanned ?? false) ? null : b.header,
      ),
      .footer => (b.footer, b.footerBottom),
      .filter => (null, b.header),
    };
    if (row.isFirstTrailingPinnedRow) top = b.pinned ?? b.row ?? top;
    final r = row.role == .data || row.role == .group
        ? row.ownRect(offset)
        : offset & row.size;
    void hLine(BorderSide? s, double y) {
      if (s != null && s.style != .none) {
        canvas.drawRect(
          .fromLTWH(r.left, y, r.width, s.width),
          _fill..color = s.color,
        );
      }
    }

    hLine(top, r.top);
    hLine(bottom, r.bottom - (bottom?.width ?? 0));
    if (b.outerColumns) {
      if (b.column case final c? when c.style != .none) {
        _drawVLine(
          canvas,
          row.rtl ? r.right - c.width / 2 : r.left + c.width / 2,
          r.top,
          r.bottom,
          c,
        );
      }
    }
  }
}

/// The canvas a row painter draws on, asked for only when it draws, so a
/// row that draws nothing records no picture (`PaintingContext.canvas`).
typedef MzCanvasOf = Canvas Function();

/// Table-scoped cache for paint-only tree guides shared across all mounted
/// rows via [MzTextCache.treeGuides].
///
/// Hoists one [MzTreeGuideRowPainter] plus cached visible-window branch
/// bitmasks and variable-height extent prefix sums so painting N visible rows
/// computes branch bits once per window/frame instead of per visible row.
@internal
final class MzTableGuideCache {
  final MzTreeGuideRowPainter _painter = MzTreeGuideRowPainter();
  int _version = 0;
  int _startCount = 0;

  /// Number of `MzTreeGuideRowPainter.start` calls performed by this cache,
  /// exposed for regression tests.
  @visibleForTesting
  int get debugStartCount => _startCount;

  int _preparedVersion = -1;
  MzTreeGuides? _guides;
  int _itemCount = -1;
  int _first = 0;
  int _last = -1;
  int? _hoverIndex;
  int? _hoverLevel;
  (int, int)? _hoverSpan;
  (int, int)? _activeSpan;
  double _progress = double.nan;
  double _indent = double.nan;
  double _anchorX = double.nan;
  TextDirection? _textDirection;

  int _extentVersion = -1;
  Object? _extentBuilder;
  (int, int)? _extentSpan;
  double _extentFallback = double.nan;
  Float64List? _extentPrefix;

  /// Invalidates cached branch bitmasks and extent prefix sums when tree
  /// topology or row heights may have changed.
  void invalidate() => _version++;

  /// Prepares and returns the shared [MzTreeGuideRowPainter] covering
  /// [rowIndex], recomputing branch bitmasks only when inputs change or
  /// [rowIndex] falls outside the cached window.
  MzTreeGuideRowPainter prepare({
    required MzTreeGuides guides,
    required int rowIndex,
    required int itemCount,
    required MzTreeItemInfo? Function(int index) treeInfoAt,
    required int? hoveredIndex,
    required int? hoveredLevel,
    required (int, int)? hoveredSpan,
    required (int, int)? activeSpan,
    required double glowProgress,
    required double indent,
    required double anchorX,
    required TextDirection textDirection,
  }) {
    final valid =
        _preparedVersion == _version &&
        _guides == guides &&
        _itemCount == itemCount &&
        rowIndex >= _first &&
        rowIndex <= _last &&
        _hoverIndex == hoveredIndex &&
        _hoverLevel == hoveredLevel &&
        _hoverSpan == hoveredSpan &&
        _activeSpan == activeSpan &&
        _progress == glowProgress &&
        _indent == indent &&
        _anchorX == anchorX &&
        _textDirection == textDirection;
    if (valid) return _painter;

    final count = math.max(itemCount, rowIndex + 1);
    final (first, last) = (
      math.max(0, rowIndex - 48),
      math.min(count - 1, rowIndex + 80),
    );
    _preparedVersion = _version;
    _guides = guides;
    _itemCount = itemCount;
    _first = first;
    _last = last;
    _hoverIndex = hoveredIndex;
    _hoverLevel = hoveredLevel;
    _hoverSpan = hoveredSpan;
    _activeSpan = activeSpan;
    _progress = glowProgress;
    _indent = indent;
    _anchorX = anchorX;
    _textDirection = textDirection;
    _startCount++;
    return _painter..start(
      guides,
      first: first,
      last: last,
      itemCount: count,
      treeInfoAt: treeInfoAt,
      hoveredIndex: hoveredIndex,
      hoveredLevel: hoveredLevel,
      hoveredSpan: hoveredSpan,
      activeSpan: activeSpan,
      glowProgress: glowProgress,
      indent: indent,
      anchorX: anchorX,
      textDirection: textDirection,
    );
  }

  /// Returns the sum of row extents for `[from, to)` inside [span] in O(1)
  /// amortized time when [ext] is provided.
  double extentSum({
    required double? Function(int index)? ext,
    required (int, int) span,
    required int from,
    required int to,
    required double fallback,
  }) {
    if (to <= from) return 0;
    if (ext == null) return (to - from) * fallback;
    final (first, last) = span;
    final len = last - first + 1;
    if (from < first || to > last + 1 || len <= 0) {
      var s = 0.0;
      for (var i = from; i < to; i++) {
        s += ext(i) ?? fallback;
      }
      return s;
    }
    if (_extentPrefix == null ||
        _extentVersion != _version ||
        !identical(_extentBuilder, ext) ||
        _extentSpan != span ||
        _extentFallback != fallback) {
      final p = _extentPrefix = Float64List(len + 1);
      var acc = 0.0;
      for (var i = 0; i < len; i++) {
        acc += ext(first + i) ?? fallback;
        p[i + 1] = acc;
      }
      _extentVersion = _version;
      _extentBuilder = ext;
      _extentSpan = span;
      _extentFallback = fallback;
    }
    return _extentPrefix![to - first] - _extentPrefix![from - first];
  }

  /// Releases retained painter resources and cached references.
  void dispose() {
    _painter.dispose();
    _guides = null;
    _extentBuilder = null;
    _extentPrefix = null;
    _preparedVersion = -1;
  }
}
