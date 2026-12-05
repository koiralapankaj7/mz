import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';

/// Text laid out once, as kept by an [MzTextCache]: one line at unbounded
/// width, or text fitted to a width (lines, ellipsis).
///
/// Follows [TextPainter]: the text is laid out once and painted many
/// times; the holders ([retain] / [release]) decide when it is disposed, as
/// [TextPainter.dispose] disposes its own.
final class MzCachedParagraph {
  MzCachedParagraph._(this.paragraph, _Key key)
    : layoutWidth = key.width,
      width = paragraph.longestLine.ceilToDouble(),
      exceeded = paragraph.didExceedMaxLines,
      height = paragraph.height,
      boxed = key.slot.boxed,
      _rtl = key.slot.direction == TextDirection.rtl;

  /// The laid-out paragraph; paint it, never lay it out again.
  final ui.Paragraph paragraph;

  /// The width the paragraph was laid out at (infinite: one line at its
  /// own width).
  final double layoutWidth;

  /// Width of the text, rounded up to whole pixels.
  final double width;

  /// Height of the text.
  final double height;

  /// Whether the text needed more lines than it was given (it was cut, or
  /// ends in an ellipsis).
  final bool exceeded;

  /// Distance from the top of the line to the alphabetic baseline.
  double get baseline => _baseline ??= paragraph.alphabeticBaseline;
  double? _baseline;

  /// Where the line's own box ([width] wide, the text at its start edge,
  /// as laid out at its own width) starts in [paragraph]: one start-aligned
  /// line laid out right to left at a wider [layoutWidth] ends at that
  /// width. [paint] places that box.
  double get start =>
      boxed && _rtl && layoutWidth.isFinite ? layoutWidth - width : 0;

  /// Whether the paragraph is one start-aligned line, placed by its box.
  final bool boxed;
  final bool _rtl;

  int _holders = 0;

  /// Holds this text until [release]: its paragraph is disposed when the
  /// last holder releases it.
  void retain() => _holders++;

  /// Lets go of a hold taken with [retain].
  void release() {
    assert(_holders > 0, 'released more often than retained');
    if (--_holders == 0) paragraph.dispose();
  }

  /// Lets go of a text that was looked up and then not used: a text no one
  /// holds (one the cache did not keep, with a capacity of 0) is disposed
  /// now; one the cache holds stays with it.
  void discard() {
    if (_holders == 0) paragraph.dispose();
  }

  /// Paints the text with the top start corner of its box (see [start]) at
  /// [offset].
  void paint(Canvas canvas, Offset offset) {
    final s = start;
    canvas.drawParagraph(paragraph, s == 0 ? offset : offset.translate(-s, 0));
  }

  /// Whether this layout shows the same text at [width] as a new one
  /// would: laid out at [width], or one line that fits [width] and fitted
  /// its own (as [TextPainter] keeps a layout whose new width still holds
  /// its lines).
  bool _serves(double width) =>
      width == layoutWidth ||
      (boxed && !exceeded && this.width <= width && this.width <= layoutWidth);
}

@immutable
final class _Key {
  _Key(this.text, this.slot, this.width)
    : hashCode = Object.hash(text, slot.hashCode, slot.boxed ? null : width);

  final Object text;
  final _StyleSlot slot;
  final double width;

  @override
  final int hashCode;

  @override
  bool operator ==(Object other) =>
      other is _Key &&
      other.hashCode == hashCode &&
      other.text == text &&
      (slot.boxed || other.width == width) &&
      (identical(other.slot, slot) || other.slot == slot);
}

@immutable
final class _StyleSlot {
  _StyleSlot(
    this.style,
    this.direction,
    this.scaler,
    this.maxLines,
    this.align, {
    required this.ellipsis,
  }) : hashCode = Object.hash(
         style,
         direction,
         scaler,
         maxLines,
         align,
         ellipsis,
       ),
       paragraphStyle = style.getParagraphStyle(
         textDirection: direction,
         textScaler: scaler,
         textAlign: align,
         maxLines: maxLines,
         ellipsis: ellipsis ? '\u2026' : null,
       ),
       textStyle = style.getTextStyle(textScaler: scaler);

  final TextStyle style;
  final TextDirection direction;
  final TextScaler scaler;
  final int? maxLines;
  final TextAlign align;
  final bool ellipsis;
  final ui.ParagraphStyle paragraphStyle;
  final ui.TextStyle textStyle;

  bool get boxed => maxLines == 1 && align == TextAlign.start;

  @override
  final int hashCode;

  bool matches(
    TextDirection d,
    TextScaler s,
    int? m,
    TextAlign a, {
    required bool ellipsis,
  }) =>
      direction == d &&
      scaler == s &&
      maxLines == m &&
      align == a &&
      this.ellipsis == ellipsis;

  @override
  bool operator ==(Object other) =>
      other is _StyleSlot &&
      other.hashCode == hashCode &&
      other.matches(direction, scaler, maxLines, align, ellipsis: ellipsis) &&
      (identical(other.style, style) || other.style == style);
}

/// A least-recently-used cache of laid-out single-line paragraphs, owned by
/// one table, which sizes it (`MzTablePerformance`) and clears it on
/// memory pressure, as `ImageCache` is. A line a row scrolled away from
/// and back to is not laid out again. The cache and each painting render
/// object retain an entry ([MzCachedParagraph.retain]); it is disposed
/// when the last lets go.
///
/// A widget in a table that paints text of its own (a timeline's labels)
/// lays it out through the table's cache ([maybeOf]): a text painted at
/// once and not held is let go with [MzCachedParagraph.discard].
///
/// For packages that extend the table (`package:mz_table/extension.dart`).
final class MzTextCache {
  /// A cache of at most [capacity] paragraphs.
  MzTextCache({int capacity = 4096})
    : assert(capacity >= 0, 'capacity must be >= 0, got $capacity'),
      _capacity = capacity;

  /// The cache the painted cells of the table around [context] lay their
  /// text out through, for a widget that paints text the same way; null
  /// outside a table. [context] builds again for another cache only.
  static MzTextCache? maybeOf(BuildContext context) =>
      MzTableScope.textCacheOf(context);

  /// Maximum number of cached paragraphs.
  ///
  /// Lowering it evicts the least recently used entries at once. Zero
  /// disables caching.
  int get capacity => _capacity;
  int _capacity;
  set capacity(int value) {
    assert(value >= 0, 'capacity must be >= 0, got $value');
    if (value == _capacity) return;
    _capacity = value;
    while (_entries.length > value) {
      _evictOldest();
    }
  }

  final _entries = <_Key, MzCachedParagraph>{};
  final _slots = <_StyleSlot>[];
  static const int _maxStyleSlots = 16;

  /// Number of cached paragraphs.
  int get length => _entries.length;

  /// Lookups ([paragraph]) answered from the cache.
  ///
  /// With [misses], for frame monitors and benchmarks: read both before
  /// and after the work to count, and subtract. [clear] keeps them.
  int get hits => _hits;
  int _hits = 0;

  /// Lookups ([paragraph]) that laid the text out.
  int get misses => _misses;
  int _misses = 0;

  /// Drops every cached paragraph. A text a render object still holds
  /// stays until it is released.
  void clear() {
    for (final entry in _entries.values) {
      entry.release();
    }
    _entries.clear();
    _slots.clear();
  }

  /// Drops every paragraph and stops using the cache.
  void dispose() => clear();

  void _evictOldest() => _entries.remove(_entries.keys.first)!.release();

  /// [text] in [style] laid out once: one line at its own width by
  /// default, or fitted to [width] in at most [maxLines] lines (null: as
  /// many as it needs), the last ending in an ellipsis when [ellipsis],
  /// aligned by [textAlign]. Cached by all of these; one line is kept
  /// once whatever its width, and the layout serves another width it fits
  /// in (its box is placed by [MzCachedParagraph.start]), as [TextPainter]
  /// keeps its layout for a new width that holds its lines.
  MzCachedParagraph paragraph(
    String text,
    TextStyle style,
    TextDirection direction,
    TextScaler scaler, {
    double width = double.infinity,
    int? maxLines = 1,
    bool ellipsis = false,
    TextAlign textAlign = TextAlign.start,
  }) => _lookUp(
    text,
    _slotOf(style, direction, scaler, maxLines, textAlign, ellipsis),
    width,
  );

  /// [paragraph] for rich text: [span] over [style].
  MzCachedParagraph span(
    InlineSpan span,
    TextStyle style,
    TextDirection direction,
    TextScaler scaler, {
    double width = double.infinity,
    int? maxLines = 1,
    bool ellipsis = false,
    TextAlign textAlign = TextAlign.start,
  }) => _lookUp(
    span,
    _slotOf(style, direction, scaler, maxLines, textAlign, ellipsis),
    width,
  );

  _StyleSlot _slotOf(
    TextStyle style,
    TextDirection direction,
    TextScaler scaler,
    int? maxLines,
    TextAlign align,
    bool ellipsis,
  ) {
    for (var i = 0; i < _slots.length; i++) {
      final slot = _slots[i];
      if (slot.matches(
            direction,
            scaler,
            maxLines,
            align,
            ellipsis: ellipsis,
          ) &&
          (identical(slot.style, style) || slot.style == style)) {
        if (i > 0) {
          _slots
            ..removeAt(i)
            ..insert(0, slot);
        }
        return slot;
      }
    }
    final slot = _StyleSlot(
      style,
      direction,
      scaler,
      maxLines,
      align,
      ellipsis: ellipsis,
    );
    if (_slots.length >= _maxStyleSlots) _slots.removeLast();
    _slots.insert(0, slot);
    return slot;
  }

  MzCachedParagraph _lookUp(Object text, _StyleSlot slot, double width) {
    final key = _Key(text, slot, width);
    final kept = _entries[key];
    if (kept != null) {
      if (kept._serves(width)) {
        _hits++;
        if (_entries.length >= _capacity) {
          _entries.remove(key);
          _entries[key] = kept;
        }
        return kept;
      }
      _entries.remove(key)!.release();
    }
    _misses++;
    final entry = MzCachedParagraph._(_layout(key), key);
    if (_capacity == 0) return entry;
    while (_entries.length >= _capacity) {
      _evictOldest();
    }
    return _entries[key] = entry..retain();
  }

  static ui.Paragraph _layout(_Key key) {
    final slot = key.slot;
    final builder = ui.ParagraphBuilder(slot.paragraphStyle)
      ..pushStyle(slot.textStyle);
    switch (key.text) {
      case final String text:
        builder.addText(text);
      case final InlineSpan span:
        span.build(builder, textScaler: slot.scaler);
    }
    final paragraph = builder.build()
      ..layout(ui.ParagraphConstraints(width: key.width));
    if (key.width == double.infinity && slot.direction == TextDirection.rtl) {
      paragraph.layout(
        ui.ParagraphConstraints(width: paragraph.longestLine.ceilToDouble()),
      );
    }
    return paragraph;
  }
}
