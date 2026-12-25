import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show ClipRectLayer, LayerHandle;
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzTreeGuideRowPainter, MzTreeGuideStyle, MzTreeGuides, MzTreeItemInfo;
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
  final Paint _fill = Paint();
  final Paint _stroke = Paint()..style = .stroke;
  final Paint _ghostLayer = Paint()..color = const Color(0x59FFFFFF);
  final Path _notePath = Path();
  MzTreeGuideRowPainter? _guides;
  List<LayerHandle<ClipRectLayer>>? _stripClips;
  List<MzColumn>? _passLeaves;
  Map<Object, int>? _passIndex;
  List<(int, int, int, int)>? _passRects;
  (int, int)? _passFill;
  (int, int, int, int)? _passFillPreview;

  /// Pre-resolves mark lookups once for the current row paint pass.
  void beginMarksPass(MzColumnSolution s) {
    final leaves = _passLeaves = row.markLeaves;
    final marks = row.cursorMarks;
    if (leaves == null || marks == null) {
      _passIndex = _passRects = _passFill = _passFillPreview = null;
      return;
    }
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

  // Releases retained minimized-strip clip layers from [keep] onward.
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
  Shader? _restingShader;
  Rect? _restingRect;

  /// Releases retained minimized-strip clip layers and cached guide shaders.
  void clearStripClips() {
    _trimStripClips(0);
    _disposeGuides();
  }

  void _disposeGuides() {
    _guides?.dispose();
    _guides = null;
  }

  /// The minimized columns' strips (R17.1): one plain fill
  /// (`MzTablePinThemeData.minimizedFill`) over the row's stripes, lines and
  /// cells, leaving the column line at the strip's end showing, as a `Flex`
  /// paints over its overflow.
  ///
  /// A strip shows only where its column does: a body strip not under a pinned
  /// column, nor under a scrolled-past one stuck at the body's edge. A header
  /// strip's widget (its expand marker) paints over the fill.
  void paintStrips(
    PaintingContext context,
    Offset offset,
    MzColumnSolution solution,
  ) {
    if (!row.hasMinimized) {
      _trimStripClips(0);
      return;
    }
    final fill = row.theme.pinTheme.minimizedFill;
    final divider = row.theme.border?.column;
    final line = divider == null || divider.style == .none
        ? 0.0
        : divider.width;
    final (w, h) = (row.size.width, row.size.height);
    // The part of the body the plain body columns show in, logical.
    final (stuckLead, stuckTrail) = solution.stuckWidths(row.bodyPixels);
    final plainStart = solution.leadingPinnedWidth + stuckLead;
    final plainEnd = w - solution.trailingPinnedWidth - stuckTrail;
    Rect physical(double start, double end) => row.rtl
        ? .fromLTRB(w - end, 0, w - start, h)
        : .fromLTRB(start, 0, end, h);
    var clipIndex = 0;
    for (final cell in row.windowCells) {
      if (!cell.minimized) continue;
      final place = row.cellPlaceOf(cell);
      if (place == null) continue;
      final clip = switch (cell.region) {
        .leading || .trailing => Offset.zero & row.size,
        .leadingScrollArea ||
        .trailingScrollArea => row.regionRect(solution, cell.region),
        .none => physical(plainStart, plainEnd),
        _ => row.regionRect(solution, .none),
      };
      final cellRect = Rect.fromLTWH(place.$1, 0, place.$2, h);
      final strip = row.rtl
          ? Rect.fromLTRB(cellRect.left + line, 0, cellRect.right, h)
          : Rect.fromLTRB(cellRect.left, 0, cellRect.right - line, h);
      final shown = strip.intersect(clip);
      if (shown.isEmpty) continue;
      if (fill != null) {
        context.canvas.drawRect(shown.shift(offset), _fill..color = fill);
      }
      if (cell.child case final child?) {
        final clips = _stripClips ??= [];
        if (clipIndex == clips.length) clips.add(LayerHandle<ClipRectLayer>());
        final hnd = clips[clipIndex++];
        final childAt =
            cellRect.topLeft + (child.parentData! as MzCellParentData).offset;
        hnd.layer = context.pushClipRect(
          row.needsCompositing,
          offset,
          cellRect.intersect(clip),
          (ctx, off) => ctx.paintChild(child, off + childAt),
          oldLayer: hnd.layer,
        );
      }
    }
    _trimStripClips(clipIndex);
  }

  static void _forEachState(
    Set<WidgetState> states,
    void Function(WidgetStatesConstraint) fn,
  ) {
    states.forEach(fn);
    if (states is MzTableStates) states.tableStates.forEach(fn);
  }

  /// Paints the row's decorations in paint order without allocating a list.
  void paintDecorations(
    MzCanvasOf canvas,
    Offset offset,
    MzRowStyle? rowStyle,
    MzTableStates states,
  ) {
    assert((offset & row.size).isFinite, 'paint rect');
    void paintOne(MzRowDecoration? dec) {
      if (dec == null) return;
      final r = _scopeRect(offset, dec.scope);
      _paintDecorationIn(
        canvas,
        row.decorationInset == null ? r : r.intersect(row.ownRect(offset)),
        dec,
      );
    }

    final role = row.role;
    final t = row.theme;
    final isData = role == .data || role == .placeholder;
    if (isData &&
        rowStyle == null &&
        t.rowBase == null &&
        (row.index.isEven || t.stripeDecoration == null) &&
        states.isEmpty &&
        states.tableStates.isEmpty) {
      return;
    }
    paintOne(switch (role) {
      .data || .placeholder =>
        rowStyle?.decoration?.resolve(states) ??
            (row.index.isOdd ? t.stripeDecoration : null) ??
            t.rowBase,
      .header => row.decoration ?? t.headerTheme?.decoration,
      .band =>
        row.decoration ?? t.bandTheme?.decoration ?? t.headerTheme?.decoration,
      .footer => row.decoration ?? t.footerTheme?.decoration,
      .group => row.decoration ?? t.groupTheme?.decoration,
      .filter =>
        row.decoration ??
            t.filterRowTheme?.decoration ??
            t.headerTheme?.decoration,
      .custom => row.decoration ?? t.rowBase,
    });
    if (isData) {
      _forEachState(states, (s) => paintOne(t.rowDecorationFor(s)));
      paintOne(rowStyle?.overlay?.resolve(states));
    } else if (role == .group && row.rowFocused) {
      paintOne(t.rowDecorationFor(WidgetState.focused));
    } else if (role == .custom && row.mouseOver) {
      paintOne(t.rowDecorationFor(WidgetState.hovered));
    }
  }

  static void _drawRect(
    Canvas canvas,
    Rect rect,
    Paint paint,
    BorderRadius? radius,
  ) => radius == null
      ? canvas.drawRect(rect, paint)
      : canvas.drawRRect(radius.toRRect(rect), paint);

  void _paintDecorationIn(MzCanvasOf canvas, Rect rect, MzRowDecoration dec) {
    if (rect.isEmpty) return;
    final radius = dec.borderRadius?.resolve(row.textDirection);
    if (dec.gradient != null || dec.color != null) {
      final p = _fill
        ..blendMode = dec.blendMode ?? .srcOver
        ..color = dec.color ?? const Color(0xff000000)
        ..shader = dec.gradient?.createShader(
          rect,
          textDirection: row.textDirection,
        );
      _drawRect(canvas(), rect, p, radius);
      p
        ..shader = null
        ..blendMode = .srcOver;
    }
    if (dec.border case final border?) {
      border.paint(
        canvas(),
        rect,
        textDirection: row.textDirection,
        borderRadius: border.isUniform ? radius : null,
      );
    }
  }

  Rect _scopeRect(Offset offset, MzRowDecorationScope scope) {
    final s = row.solution!;
    switch (scope) {
      case MzScopeFull():
        return offset & row.size;
      case MzScopeBodyOnly():
        return row.regionRect(s, .none).shift(offset);
      case MzScopeCellRange(:final start, :final end):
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
            ? .zero
            : Rect.fromLTRB(left, 0, right, row.size.height).shift(offset);
    }
  }

  /// The pinned regions' fill (`MzTablePinThemeData.fill`) over the row's
  /// decoration, so the body slides under the pins.
  void paintPinnedFill(
    MzCanvasOf canvas,
    Offset offset,
    MzColumnSolution s,
    MzTableStates rowStates,
  ) {
    final color = switch (row.role) {
      .header || .band || .filter => null,
      _ => row.theme.pinTheme.fill,
    };
    if (color == null) return;
    final paint = _fill..color = color;
    final w = row.size.width;
    final h = row.size.height;
    void band(double x, double width) {
      if (width > 0) {
        final rect = Rect.fromLTWH(offset.dx + x, offset.dy, width, h);
        canvas().drawRect(rect, paint);
        if (row.role == .data &&
            (rowStates.isNotEmpty || rowStates.tableStates.isNotEmpty)) {
          _paintRowStateTints(canvas(), rect, rowStates);
        }
      }
    }

    band(row.rtl ? w - s.leadingPinnedWidth : 0, s.leadingPinnedWidth);
    band(row.rtl ? 0 : w - s.trailingPinnedWidth, s.trailingPinnedWidth);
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
    final isDragged =
        row.plan.preview?.value?.draggedId == cell.column.id &&
        (row.role == .data || row.role == .header);
    final dragMode = isDragged ? row.dragSourceMode : null;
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
    // The cell's border with its fill, then the column line over them,
    // as on a widget cell (a band cell's line under it meets the column
    // line at the cell's end).
    if (cell.style case final style?) {
      _paintCellBorder(canvas, rect, style, states);
    }
    _paintColumnLine(canvas, rect, offset, cell);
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
    final gradient = style.gradient;
    if (gradient == null) return;
    final paint = _fill
      ..color = const Color(0xff000000)
      ..shader = gradient.createShader(rect, textDirection: row.textDirection);
    _drawRect(canvas(), rect, paint, style.borderRadius);
    paint.shader = null;
  }

  void _paintCellBorder(
    MzCanvasOf canvas,
    Rect rect,
    MzCellStyle style,
    Set<WidgetState> states,
  ) {
    final border = style.border?.resolve(states);
    border?.paint(
      canvas(),
      rect,
      borderRadius: border.isUniform ? style.borderRadius : null,
      textDirection: row.textDirection,
    );
  }

  // The box that shows that a cell can be edited.
  void _paintEditableBox(
    MzCanvasOf canvas,
    Rect rect,
    MzRowCell cell,
    Set<WidgetState> states,
  ) {
    final theme = row.theme.cellTheme;
    final style = theme.editableCellStyle;
    if (style == null ||
        !style.paints ||
        !row.isEditableCell(cell) ||
        row.showsEditor(cell.column.id)) {
      return;
    }
    final inset =
        theme.editableCellInset ??
        const EdgeInsets.symmetric(horizontal: 4, vertical: 4);
    final box = inset.resolve(row.textDirection).deflateRect(rect);
    if (box.width <= 0 || box.height <= 0) return;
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
    if (inner.width <= 0 || inner.height <= 0) return;
    final width = inner.width * bar.fraction.clamp(0, 1);
    final x = row.rtl ? inner.right - width : inner.left;
    canvas().drawRect(
      Rect.fromLTWH(x, inner.top, width, inner.height),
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
      _paintValidation(canvas(), rect, result);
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
        row.role == .group && cell.column.id == row.checkboxColumn) {
      cell.column.paint?.call(canvas(), rect, row.index);
    }
    final painter = row.role == .data ? row.style?.painter : null;
    return painter != null &&
        painter(
          canvas(),
          rect,
          MzCellPaintDetails(
            row: row.index,
            column: cell.column,
            states: states,
            textDirection: row.textDirection,
            textScaler: row.textScaler,
            textStyle: textStyle ?? row.textStyle,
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
    final clips =
        at.dx < rect.left ||
        at.dx + paragraph.width > rect.right + 0.5 ||
        at.dy < rect.top ||
        at.dy + paragraph.height > rect.bottom + 0.5;
    if (clips) {
      canvas()
        ..save()
        ..clipRect(rect);
    }
    paragraph.paint(canvas(), at);
    if (clips) canvas().restore();
  }

  /// Paints [toggle] above widget-cell tree guides so disclosure chevrons
  /// keep the same z-order across painted and widget cells.
  void paintToggleGlyph(
    Canvas canvas,
    Rect rect,
    MzCachedParagraph toggle,
    MzRowCell cell,
  ) => _paintGlyph(canvas, rect, toggle, cell.toggleX, cell.toggleMirror);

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
      _disposeGuides();
      return;
    }
    final isCustom = guides.painter != null;
    final info = row.treeInfoAt(row.index);
    if (info == null ||
        (!isCustom &&
            guides.style != MzTreeGuideStyle.thread &&
            info.depth <= 0 &&
            !info.connectsToNext)) {
      row.inGlowingBranch = false;
      return;
    }

    final pad = row.texts.paddingOf(cell);
    final gutter = Rect.fromLTRB(
      rect.left + (row.rtl ? 0 : pad.left),
      rect.top,
      rect.right - (row.rtl ? pad.right : 0),
      rect.bottom,
    );
    if (gutter.isEmpty) return;

    final indent = row.resolvedTreeIndent;
    final hl = guides.highlight;
    final glow = row.treeGuideGlow?.value ?? 0;
    final progress = hl == null ? 0.0 : hl.curve.transform(glow);
    final painter = _startGuides(guides, info, indent, progress);
    // Built-in guides paint from the cell's own origin, so that the resting
    // gradient's shader stays the same while the table scrolls (a row is no
    // repaint boundary).
    final place = isCustom ? rect : Offset.zero & rect.size;
    final (branch, anchorRatio) = _branchOf(painter, place);
    canvas.save();
    if (!isCustom) canvas.translate(rect.left, rect.top);
    if (isCustom || guides.startIndent + info.depth * indent > gutter.width) {
      canvas.clipRect(place);
    }
    Shader? activeShader;
    Shader? glowShader;
    try {
      final band = _continuousGradientBand(place, row.treeItemCount);
      Shader? restingShader;
      if (!isCustom) {
        _restingRect = band.rect;
        restingShader = _restingShader = painter.restingShaderFor(
          band.rect,
          mirrored: band.mirrored,
        );
        if (painter.isInActiveBranch ||
            painter.isInHoveredBranch ||
            painter.alwaysGlows) {
          final isActive = painter.hasActiveGuide || painter.alwaysGlows;
          final color = isActive ? guides.activeColor : guides.hoverColor;
          (:activeShader, :glowShader) = MzTreeGuides.buildBranchShaders(
            branchBounds: branch,
            highlight: hl,
            glowProgress: progress,
            anchorRatio: anchorRatio,
            axis: Axis.vertical,
            baseColor: color ?? guides.restingColor,
            activeGradient: isActive
                ? guides.activeGradient
                : guides.hoverGradient,
          );
        }
      }
      painter.paint(
        canvas,
        place,
        gutterRect: gutter.shift(place.topLeft - rect.topLeft),
        branchRect: branch,
        gradientRect: band.rect,
        glowAnchorRatio: anchorRatio,
        restingShader: restingShader,
        activeShader: activeShader,
        glowShader: glowShader,
      );
    } finally {
      activeShader?.dispose();
      glowShader?.dispose();
      canvas.restore();
    }
  }

  // Finds the branches that run through the row, and tells the row and its
  // table what glows.
  MzTreeGuideRowPainter _startGuides(
    MzTreeGuides guides,
    MzTreeItemInfo info,
    double indent,
    double glowProgress,
  ) {
    final hover = row.treeGuideHover;
    final painter = (_guides ??= MzTreeGuideRowPainter())
      ..start(
        guides,
        first: row.index,
        last: row.index,
        itemCount: row.treeItemCount,
        treeInfoAt: row.treeInfoAt,
        hoveredIndex: hover?.index,
        hoveredLevel: hover?.level,
        hoveredSpan: hover?.span,
        activeSpan: row.activeGuideSpan,
        glowProgress: glowProgress,
        indent: indent,
        anchorX: guides.anchorX ?? row.texts.toggleSize * 0.5,
        textDirection: row.textDirection,
      )
      ..moveTo(row.index, info);
    if (painter.alwaysGlows) row.notifyConditionalGuideGlow();
    row.inGlowingBranch = painter.isGlowing;
    return painter;
  }

  // Where the highlighted branch of the row in [place] lies, and how far down
  // it the anchor of its item is.
  (Rect, double) _branchOf(MzTreeGuideRowPainter painter, Rect place) {
    final span = painter.followsActiveBranch
        ? painter.activeSpan
        : (painter.isInHoveredBranch ? painter.hoveredSpan : null);
    if (span == null) return (place, 0.5);
    final target = painter.isInActiveBranch
        ? row.treeGuides?.activeIndex
        : row.treeGuideHover?.index;
    final (first, last) = span;
    return (
      row.guideSpanBounds(span, place),
      target == null || last <= first
          ? 0.5
          : (target - first + 0.5) / (last - first + 1),
    );
  }

  // Continuous positive-height content-space rect for resting
  // [MzTreeGuides.gradient] so vertical gradients flow seamlessly across
  // adjacent rows without per-row banding or invalidating row
  // `RepaintBoundary` caches during scroll.
  ({Rect rect, bool mirrored}) _continuousGradientBand(
    Rect rect,
    int itemCount,
  ) {
    final vctx = row.guideVerticalContext;
    if (vctx == null || rect.height <= 0) {
      return (rect: rect, mirrored: false);
    }
    final total = itemCount * rect.height;
    final band = vctx.viewportExtent;
    if (total <= band && total > 0) {
      final top = rect.top - row.index * rect.height;
      return (
        rect: Rect.fromLTRB(rect.left, top, rect.right, top + total),
        mirrored: false,
      );
    }
    final rowPos = math.max<double>(0, row.index * rect.height);
    final tile = rowPos ~/ band;
    final inTile = rowPos - tile * band;
    final top = rect.top - inTile;
    return (
      rect: Rect.fromLTRB(rect.left, top, rect.right, top + band),
      mirrored: tile.isOdd,
    );
  }

  void _paintGlyph(
    Canvas canvas,
    Rect clip,
    MzCachedParagraph glyph,
    double dx,
    bool mirror,
  ) {
    final at = Offset(clip.left + dx, clip.center.dy - glyph.height / 2);
    final overflows =
        at.dx < clip.left ||
        at.dx + glyph.width > clip.right + 0.5 ||
        at.dy < clip.top ||
        at.dy + glyph.height > clip.bottom + 0.5;
    if (!mirror && !overflows) return glyph.paint(canvas, at);
    canvas.save();
    if (overflows) canvas.clipRect(clip);
    if (mirror) {
      canvas
        ..translate(at.dx + glyph.width, at.dy)
        ..scale(-1, 1);
      glyph.paint(canvas, Offset.zero);
    } else {
      glyph.paint(canvas, at);
    }
    canvas.restore();
  }

  // A placeholder row's skeleton bar in [cell]: a rounded bar inside its
  // text padding, placed as the column aligns its text, of a length
  // that varies by row and column but stays the same for each
  // (`MzTableCellThemeData.placeholderColor`).
  void _paintSkeleton(Canvas canvas, Rect rect, MzRowCell cell) {
    final color = row.theme.cellTheme.placeholderColor;
    final inner = row.texts.paddingOf(cell).deflateRect(rect);
    if (color == null || inner.width <= 0 || inner.height <= 0) return;
    final id = cell.column.id;
    final fraction = 0.45 + (row.index * 31 + id.hashCode).abs() % 40 / 100;
    final alignX = cell.column.textAlignment.resolve(row.textDirection).x;
    final height = math.min(10, inner.height * 0.4).toDouble();
    final width = inner.width * fraction;
    final left = inner.left + (inner.width - width) * (alignX + 1) / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, inner.center.dy - height / 2, width, height),
        Radius.circular(height / 2),
      ),
      _fill..color = color,
    );
  }

  // The frame of a cell's validation [result], in the color of its
  // severity (`MzTableCellThemeData.errorColor`, `warningColor`,
  // `infoColor`).
  void _paintValidation(Canvas canvas, Rect rect, MzValidation result) {
    final cells = row.theme.cellTheme;
    final color = switch (result.severity) {
      .error => cells.errorColor,
      .warning => cells.warningColor,
      .info => cells.infoColor,
    };
    if (color == null || rect.width < 2 || rect.height < 2) return;
    canvas.drawRect(
      rect.deflate(1),
      _stroke
        ..color = color
        ..strokeWidth = 1.5,
    );
  }

  /// Paints the non-blocking saving indicator inside [rect] according to the
  /// active `MzTableEditing` / `MzTableCellThemeData` saving configuration.
  void paintSaving(Canvas canvas, Rect rect) {
    if (rect.width <= 2 || rect.height <= 2) return;
    final cells = row.theme.cellTheme;
    final customPainter = row.edits?.savingPainter ?? cells.savingPainter;
    final style =
        row.edits?.savingStyle ?? cells.savingStyle ?? MzCellSavingStyle.line;
    final color = cells.savingColor ?? const Color(0xFF000000);
    final reducedMotion = row.savingReducedMotion;
    final progress = reducedMotion ? 0.0 : (row.saving?.value ?? 0.0);
    if (customPainter != null) {
      customPainter(canvas, rect, progress, color, row.textDirection);
      return;
    }
    switch (style) {
      case MzCellSavingStyle.none:
        return;
      case MzCellSavingStyle.line:
        final thickness = math.min(cells.savingThickness ?? 2.0, rect.height);
        final resolved = (cells.savingAlignment ?? Alignment.bottomCenter)
            .resolve(row.textDirection);
        final y = resolved.y < 0 ? rect.top : rect.bottom - thickness;
        if (reducedMotion) {
          canvas.drawRect(
            Rect.fromLTWH(rect.left, y, rect.width, thickness),
            _fill..color = color.withValues(alpha: 0.45),
          );
          return;
        }
        canvas.drawRect(
          Rect.fromLTWH(rect.left, y, rect.width, thickness),
          _fill..color = color.withValues(alpha: 0.16),
        );
        final barWidth = rect.width * 0.35;
        final travel = rect.width + barWidth;
        final start = row.rtl
            ? rect.right - progress * travel
            : rect.left - barWidth + progress * travel;
        final barLeft = start.clamp(rect.left, rect.right);
        final barRight = (start + barWidth).clamp(rect.left, rect.right);
        if (barRight > barLeft) {
          canvas.drawRect(
            Rect.fromLTRB(barLeft, y, barRight, y + thickness),
            _fill..color = color,
          );
        }
      case MzCellSavingStyle.shimmer:
        if (reducedMotion) {
          canvas.drawRect(rect, _fill..color = color.withValues(alpha: 0.10));
          return;
        }
        final center = row.rtl ? 1.5 - progress * 2.0 : -0.5 + progress * 2.0;
        final shader = LinearGradient(
          begin: Alignment(center - 0.5, 0),
          end: Alignment(center + 0.5, 0),
          colors: [
            color.withValues(alpha: 0),
            color.withValues(alpha: 0.18),
            color.withValues(alpha: 0),
          ],
        ).createShader(rect);
        final paint = _fill..shader = shader;
        canvas.drawRect(rect, paint);
        paint.shader = null;
        shader.dispose();
      case MzCellSavingStyle.spinner:
        final insetPad = math.min<double>(
          4,
          math.min(rect.width, rect.height) * 0.15,
        );
        final inset = rect.deflate(insetPad);
        final diameter = math.min(
          cells.savingSize ?? 12.0,
          math.min(inset.width, inset.height),
        );
        final box = (cells.savingAlignment ?? AlignmentDirectional.topEnd)
            .resolve(row.textDirection)
            .inscribe(Size.square(diameter), inset);
        final strokeW = math.min(cells.savingThickness ?? 2.0, diameter * 0.4);
        final track = _stroke
          ..color = color.withValues(alpha: 0.2)
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.round;
        canvas.drawOval(box, track);
        final startAngle = reducedMotion
            ? -math.pi / 2
            : progress * math.pi * 2 - math.pi / 2;
        canvas.drawArc(
          box,
          startAngle,
          math.pi * 1.35,
          false,
          _stroke
            ..color = color
            ..strokeWidth = strokeW
            ..strokeCap = StrokeCap.round,
        );
        _stroke.strokeCap = StrokeCap.butt;
      case MzCellSavingStyle.dot:
        final insetPad = math.min<double>(
          4,
          math.min(rect.width, rect.height) * 0.15,
        );
        final inset = rect.deflate(insetPad);
        final diameter = math.min(
          cells.savingSize ?? 6.0,
          math.min(inset.width, inset.height),
        );
        final box = (cells.savingAlignment ?? AlignmentDirectional.topEnd)
            .resolve(row.textDirection)
            .inscribe(Size.square(diameter), inset);
        final alpha = reducedMotion
            ? 0.75
            : 0.35 + 0.65 * (0.5 - 0.5 * math.cos(progress * math.pi * 2));
        canvas.drawOval(box, _fill..color = color.withValues(alpha: alpha));
    }
  }

  void _paintSideEdges(
    Canvas canvas,
    Rect rect,
    BorderSide side, {
    bool top = true,
    bool bottom = true,
    bool left = true,
    bool right = true,
  }) {
    if (side.style == .none || side.width <= 0) return;
    final p = _stroke
      ..color = side.color
      ..strokeWidth = side.width;
    final out = side.strokeOutset;
    final m = (side.strokeInset - out) / 2;
    if (top && bottom && left && right) {
      return canvas.drawRect(rect.deflate(m), p);
    }
    final (l, t, r, b) = (
      rect.left - out,
      rect.top - out,
      rect.right + out,
      rect.bottom + out,
    );
    void seg(double x1, double y1, double x2, double y2) =>
        canvas.drawLine(Offset(x1, y1), Offset(x2, y2), p);
    if (top) seg(l, rect.top + m, r, rect.top + m);
    if (bottom) seg(l, rect.bottom - m, r, rect.bottom - m);
    if (left) seg(rect.left + m, t, rect.left + m, b);
    if (right) seg(rect.right - m, t, rect.right - m, b);
  }

  void _drawDashedLine(Canvas canvas, Offset a, Offset b, Paint paint) {
    const dash = 4.0;
    const gap = 3.0;
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final total = math.sqrt(dx * dx + dy * dy);
    if (total <= 0) return;
    final (ux, uy) = (dx / total, dy / total);
    for (var d = 0.0; d < total; d += dash + gap) {
      final end = math.min(d + dash, total);
      canvas.drawLine(
        Offset(a.dx + ux * d, a.dy + uy * d),
        Offset(a.dx + ux * end, a.dy + uy * end),
        paint,
      );
    }
  }

  void _paintDashedEdges(
    Canvas canvas,
    Rect rect,
    Color color, {
    required bool top,
    required bool bottom,
    required bool left,
    required bool right,
  }) {
    const w = 1.5;
    const m = w / 2;
    final paint = _stroke
      ..color = color
      ..strokeWidth = w;
    if (top) {
      _drawDashedLine(
        canvas,
        Offset(rect.left, rect.top + m),
        Offset(rect.right, rect.top + m),
        paint,
      );
    }
    if (bottom) {
      _drawDashedLine(
        canvas,
        Offset(rect.left, rect.bottom - m),
        Offset(rect.right, rect.bottom - m),
        paint,
      );
    }
    if (left) {
      _drawDashedLine(
        canvas,
        Offset(rect.left + m, rect.top),
        Offset(rect.left + m, rect.bottom),
        paint,
      );
    }
    if (right) {
      _drawDashedLine(
        canvas,
        Offset(rect.right - m, rect.top),
        Offset(rect.right - m, rect.bottom),
        paint,
      );
    }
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
      if (cursorHere && ring != null) _paintSideEdges(canvas, rect, ring);
      return;
    }
    if (_passFillPreview case (final r0, final r1, final c0, final c1)
        when row.index >= r0 && row.index <= r1 && end >= c0 && at <= c1) {
      final accent = marks.fillHandleColor ?? marks.rangeBorder?.color;
      if (accent != null) {
        if (!row.isRowEnabled ||
            !marks.isSelectedIn(
              row.index,
              at,
              _passLeaves!,
              _passRects!,
              end: end,
            )) {
          final tint = marks.selectedColor ?? accent.withValues(alpha: 0.14);
          canvas.drawRect(rect, _fill..color = tint);
        }
        final top = row.index == r0;
        final bottom = row.index == r1;
        final lead = at <= c0;
        final trail = end >= c1;
        if (top || bottom || lead || trail) {
          _paintDashedEdges(
            canvas,
            rect,
            accent,
            top: top,
            bottom: bottom,
            left: row.rtl ? trail : lead,
            right: row.rtl ? lead : trail,
          );
        }
      }
    }
    if (marks.rangeBorder case final side? when side.width > 0) {
      final e = marks.rangeEdgesIn(row.index, at, _passRects!, end: end);
      if (e.top || e.bottom || e.left || e.right) {
        _paintSideEdges(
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
    if (cursorHere && ring != null) _paintSideEdges(canvas, rect, ring);
    if (marks.fillHandleColor case final color?) {
      if (_passFill case (final hRow, final place)
          when hRow == row.index && place >= at && place <= end) {
        const s = MzCursorRangeMarks.fillHandleSize;
        final x = row.rtl ? rect.left : rect.right - s;
        canvas.drawRect(
          Rect.fromLTWH(x, rect.bottom - s, s, s),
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
    final hovered = row.hoveredTableColumn == cell.column.id;
    final resolved = style.decoration?.resolve(
      hovered ? const {WidgetState.hovered} : const <WidgetState>{},
    );
    if (!style.highlighted && resolved == null) return;
    final decoration =
        resolved ??
        row.theme.cellTheme.highlightedColumnDecoration ??
        MzRowDecoration(
          color:
              ((cell.textStyle ?? row.textStyle).color ??
                      const Color(0xff000000))
                  .withValues(alpha: 0.08),
        );
    var target = rect;
    if (cell.ids.length > 1) {
      final w = row.solution?.widthById[cell.column.id];
      if (w != null && w < rect.width) {
        final x = row.rtl ? rect.right - w : rect.left;
        target = Rect.fromLTWH(x, rect.top, w, rect.height);
      }
    }
    _paintDecorationIn(canvas, target, decoration);
  }

  // The marker of a cell with a note: a small triangle in its top end
  // corner, in the theme's note colour.
  /// Paints a cell's note corner triangle inside [rect].
  void paintNoteMarker(MzCanvasOf canvas, Rect rect) {
    final color = row.theme.cellTheme.noteMarkerColor;
    if (color == null) return;
    final side = math.min<double>(6, math.min(rect.width, rect.height));
    if (side <= 0) return;
    final x = row.rtl ? rect.left : rect.right;
    final inward = row.rtl ? side : -side;
    _notePath
      ..reset()
      ..moveTo(x, rect.top)
      ..lineTo(x + inward, rect.top)
      ..lineTo(x, rect.top + side)
      ..close();
    canvas().drawPath(_notePath, _fill..color = color);
  }

  // The flash of [cell], faded by the table's flash, over the cell's
  // background and under its text.
  void _paintFlash(Canvas canvas, Rect rect, MzRowCell cell) {
    final t = row.flash?.value ?? 1;
    final key = row.markKey;
    final id = cell.column.id;
    if (t >= 1 ||
        key == null ||
        !row.marks!.markedColumns.contains(id) ||
        !row.marks!.flashesAt(key, id)) {
      return;
    }
    final color = row.theme.cellTheme.flashColor ?? const Color(0x3D2196F3);
    canvas.drawRect(
      rect,
      _fill..color = color.withValues(alpha: color.a * (1 - t)),
    );
  }

  void _drawVLine(Canvas c, double x, double top, double bottom, BorderSide s) {
    c.drawLine(
      Offset(x, top),
      Offset(x, bottom),
      _stroke
        ..color = s.color
        ..strokeWidth = s.width,
    );
  }

  // The line at the trailing edge of [cell] (`MzTableBorder.column`, or
  // the own [MzColumn.divider] of the last column the cell covers).
  void _paintColumnLine(
    MzCanvasOf canvas,
    Rect rect,
    Offset offset,
    MzRowCell cell,
  ) {
    final border = row.theme.border;
    final last = cell.ids.isEmpty
        ? cell.column
        : row.plan.columnById(cell.ids.last) ?? cell.column;
    final side = last.divider ?? border?.column;
    if (side == null || side.style == .none || rect.width <= 0) {
      return;
    }
    final solution = row.solution!;
    if (!(border?.columnAtRegionEnds ?? true) &&
        solution.regionEndIds.contains(last.id)) {
      if (cell.region == .trailingScrollArea &&
          solution.trailingPinnedWidth > solution.trailingScrollAreaWidth) {
        final area = row.regionRect(solution, .trailingScrollArea);
        final x = row.rtl
            ? area.left + side.width / 2
            : area.right - side.width / 2;
        _drawVLine(canvas(), offset.dx + x, rect.top, rect.bottom, side);
      }
      if (!(border?.columnBeforeGap ?? false) ||
          _gapAfter(solution, last.id) <= 0.5) {
        return;
      }
    }
    final edge = row.rtl ? rect.left - offset.dx : rect.right - offset.dx;
    if (!(border?.outerColumns ?? false) &&
        (row.rtl ? edge <= 0.5 : edge >= row.size.width - 0.5)) {
      return;
    }
    final x = row.rtl
        ? rect.left + side.width / 2
        : rect.right - side.width / 2;
    _drawVLine(canvas(), x, rect.top, rect.bottom, side);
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
    if (dec == null || (dec.gradient == null && dec.color == null)) return;
    final target = dec.scope is MzScopeFull
        ? rect
        : rect.intersect(_scopeRect(offset, dec.scope));
    if (target.isEmpty) return;
    final p = _fill
      ..blendMode = dec.blendMode ?? .srcOver
      ..color = dec.color ?? const Color(0xff000000)
      ..shader = dec.gradient?.createShader(
        target,
        textDirection: row.textDirection,
      );
    canvas().drawRect(target, p);
    p
      ..shader = null
      ..blendMode = .srcOver;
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
    final role = row.role;
    final t = row.theme;
    final isHeader = role == .header || role == .band || role == .filter;
    final tokens = t.tokens ?? MzTableTokens.fallback;
    canvas().drawRect(rect, _fill..color = t.opaqueFill(tokens));
    final isData = role == .data || role == .placeholder;
    final rowStyle = row.rowStyle;
    _paintDecorationFill(canvas, offset, rect, switch (role) {
      .data || .placeholder =>
        rowStyle?.decoration?.resolve(rowStates) ??
            (row.index.isOdd ? t.stripeDecoration : null) ??
            t.rowBase,
      .header => row.decoration ?? t.headerTheme?.decoration,
      .band =>
        row.decoration ?? t.bandTheme?.decoration ?? t.headerTheme?.decoration,
      .footer => row.decoration ?? t.footerTheme?.decoration,
      .group => row.decoration ?? t.groupTheme?.decoration,
      .filter =>
        row.decoration ??
            t.filterRowTheme?.decoration ??
            t.headerTheme?.decoration,
      .custom => row.decoration ?? t.rowBase,
    });
    if (!isHeader) {
      if (t.pinTheme.fill case final pinFill?) {
        canvas().drawRect(rect, _fill..color = pinFill);
      }
    }
    if (isData) {
      if (rowStates.isNotEmpty ||
          (rowStates is MzTableStates && rowStates.tableStates.isNotEmpty)) {
        _paintRowStateTints(canvas(), rect, rowStates);
      }
      _paintDecorationFill(
        canvas,
        offset,
        rect,
        rowStyle?.overlay?.resolve(rowStates),
      );
    } else if (role == .group && row.rowFocused) {
      _paintDecorationFill(
        canvas,
        offset,
        rect,
        t.rowDecorationFor(WidgetState.focused),
      );
    } else if (role == .custom && row.mouseOver) {
      _paintDecorationFill(
        canvas,
        offset,
        rect,
        t.rowDecorationFor(WidgetState.hovered),
      );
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
    final border = row.theme.border;
    final fill = row.theme.cellTheme.rowSpanColor;
    if (border == null || fill == null || row.geometry == null) return;
    final top = row.lines?.top ?? border.rowTop;
    final bottom = row.lines?.bottom ?? border.row;
    final marks = row.cursorMarks;
    final cellSelectColor = row.theme.cellTheme.colorFor(WidgetState.selected);
    for (final cell in row.windowCells) {
      if (!cell.joinsUp && !cell.joinsDown) continue;
      final rect = row.cellRect(offset, cell);
      if (rect == null) continue;
      final region = cell.region;
      final plain = region == .leading || region == .trailing;
      final canvas = canvasOf()..save();
      if (!plain) canvas.clipRect(row.clipOf(s, region).shift(offset));
      final at = marks != null && _passRects != null && cellSelectColor != null
          ? (_passIndex?[cell.column.id] ?? -1)
          : -1;
      final cellSelected =
          at >= 0 &&
          !rowStates.contains(WidgetState.disabled) &&
          marks!.isSelectedIn(
            row.index,
            at,
            _passLeaves!,
            _passRects!,
            end: row.lastPlaceOf(cell, at),
          );
      void cover(Rect strip) {
        canvas.drawRect(strip, _fill..color = fill);
        _paintRowStateTints(canvas, strip, rowStates);
        if (cellSelected) {
          canvas.drawRect(strip, _fill..color = cellSelectColor!);
        }
      }

      if (cell.joinsUp && top != null) {
        cover(.fromLTWH(rect.left, rect.top, rect.width, top.width));
      }
      if (cell.joinsDown && bottom != null) {
        cover(
          .fromLTWH(
            rect.left,
            rect.bottom - bottom.width,
            rect.width,
            bottom.width,
          ),
        );
      }
      canvas.restore();
    }
  }

  void paintRowLines(MzCanvasOf canvasOf, Offset offset) {
    final b = row.theme.border;
    if (b == null) return;
    var (top, bottom) = switch (row.role) {
      .data || MzTableRowRole.group when row.lines != null => (
        row.lines!.top,
        row.lines!.bottom,
      ),
      .data || MzTableRowRole.group when b.skipFirst => (
        row.index == 0 ? null : b.row,
        null,
      ),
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
    if (row.isFirstTrailingPinnedRow) {
      top = b.pinned ?? b.row ?? top;
    }
    final rect = row.role == .data || row.role == .group
        ? row.ownRect(offset)
        : offset & row.size;
    _paintHorizSide(canvasOf, rect, top, atTop: true);
    _paintHorizSide(canvasOf, rect, bottom, atTop: false);
    final col = b.column;
    if (b.outerColumns && col != null && col.style != .none) {
      final half = col.width / 2;
      _drawVLine(
        canvasOf(),
        row.rtl ? rect.right - half : rect.left + half,
        rect.top,
        rect.bottom,
        col,
      );
    }
  }

  void _paintHorizSide(
    MzCanvasOf canvasOf,
    Rect rect,
    BorderSide? side, {
    required bool atTop,
  }) {
    if (side == null || side.style == .none) return;
    final w = side.width;
    canvasOf().drawRect(
      .fromLTWH(rect.left, atTop ? rect.top : rect.bottom - w, rect.width, w),
      _fill..color = side.color,
    );
  }
}

/// The canvas a row painter draws on, asked for only when it draws, so a
/// row that draws nothing records no picture (`PaintingContext.canvas`).
typedef MzCanvasOf = Canvas Function();
