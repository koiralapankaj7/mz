/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
library;

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/pinning/mz_pin_shadow.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';

final RegExp _beforeMinus = RegExp(
  r'^(?=[-\u2212]\p{Sc}?[0-9])',
  multiLine: true,
  unicode: true,
);

/// [text] as it is shown in [direction].
///
/// From right to left the minus of a number would stand behind it, as in
/// "36.34-": a left-to-right mark holds it in front. Only for what is painted;
/// copy, export and semantics keep the text of the cell.
@internal
String mzHoldMinus(String text, TextDirection direction) =>
    direction == TextDirection.ltr
    ? text
    : text.replaceAll(_beforeMinus, '\u200e');

/// A reference-counted, pre-laid-out [ui.Paragraph] managed by [MzTextCache].
///
/// Paragraphs are laid out once—either as a single unbounded line or wrapped
/// to a target width—and painted across multiple frames. Lifetime is managed
/// through [retain] and [release]; the underlying [paragraph] is disposed once
/// its reference count reaches zero.
///
/// See also:
///
///  * [MzTextCache], which creates and caches instances of this class.
///  * [TextPainter], Flutter's general-purpose text layout utility.
final class MzCachedParagraph {
  MzCachedParagraph._(this.paragraph, _Key key)
    : layoutWidth = key.width,
      exactWidth = paragraph.longestLine,
      width = paragraph.longestLine.ceilToDouble(),
      exceeded = paragraph.didExceedMaxLines,
      height = paragraph.height,
      boxed = key.slot.boxed,
      _rtl = key.slot.direction == TextDirection.rtl;

  /// The underlying laid-out [ui.Paragraph] ready for painting.
  ///
  /// Must not be laid out again after creation.
  final ui.Paragraph paragraph;

  /// The width constraint at which [paragraph] was laid out, or
  /// [double.infinity] for an unbounded single line.
  final double layoutWidth;

  /// The unrounded laid-out width of the longest line in logical pixels, used
  /// for exact horizontal alignment without 1 px rounding wobble.
  final double exactWidth;

  /// The laid-out width of the longest line, rounded up to whole pixels.
  final double width;

  /// The total laid-out height of [paragraph] in logical pixels.
  final double height;

  /// Whether the text exceeded its maximum line limit and was truncated or
  /// ellipsized.
  final bool exceeded;

  /// Whether [paragraph] was ellipsized down to an empty line (zero visible
  /// glyph width) because the layout width was narrower than the ellipsis.
  bool get blank => _blank ??= _computeBlank();
  bool? _blank;

  bool _computeBlank() {
    if (!exceeded) return false;
    final lines = paragraph.computeLineMetrics();
    return lines.isEmpty || lines.every((l) => l.width <= 0);
  }

  /// The distance from the top of the paragraph to its alphabetic baseline.
  double get baseline => _baseline ??= paragraph.alphabeticBaseline;
  double? _baseline;

  /// The horizontal offset of the text's start box inside [paragraph].
  ///
  /// For a right-to-left single start-aligned line laid out at a finite
  /// [layoutWidth] wider than [width], this equals `layoutWidth - width`;
  /// otherwise it is `0`. [paint] translates by this offset automatically.
  double get start =>
      boxed && _rtl && layoutWidth.isFinite ? layoutWidth - exactWidth : 0;

  /// Whether [paragraph] is a single start-aligned line positioned by its tight
  /// bounding box.
  final bool boxed;
  final bool _rtl;

  int _holders = 0;

  /// Increments the reference count, keeping [paragraph] alive until a matching
  /// [release] call.
  void retain() => _holders++;

  /// Decrements the reference count and disposes [paragraph] when the last
  /// holder releases it.
  ///
  /// Asserts in debug mode that [release] is not called more times than
  /// [retain].
  void release() {
    assert(_holders > 0, 'released more often than retained');
    if (--_holders == 0) paragraph.dispose();
  }

  /// Disposes [paragraph] immediately if no holder has retained it.
  ///
  /// Intended for one-shot lookups (such as when [MzTextCache.capacity] is `0`)
  /// that paint immediately without retaining the entry; cached entries retain
  /// a hold and are unaffected.
  void discard() {
    if (_holders == 0) paragraph.dispose();
  }

  /// Paints [paragraph] onto [canvas] with the top-start corner of its text box
  /// at [offset].
  void paint(Canvas canvas, Offset offset) {
    final s = start;
    canvas.drawParagraph(paragraph, s == 0 ? offset : offset.translate(-s, 0));
  }

  // Whether this layout matches a fresh layout at [width]: either laid out at
  // [width] directly, or a single boxed line that fits within both widths.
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

/// What the system asks of every text, as `Text` lays it over the style that
/// the app gave: bold text, the spacing of lines, letters and words, and the
/// language.
typedef _TextSettings = ({
  TextStyle? weight,
  TextStyle? spacing,
  Locale? locale,
});

const _TextSettings _noSettings = (weight: null, spacing: null, locale: null);

_TextSettings _settingsOf(BuildContext context) {
  final height = MediaQuery.maybeLineHeightScaleFactorOverrideOf(context);
  final letters = MediaQuery.maybeLetterSpacingOverrideOf(context);
  final words = MediaQuery.maybeWordSpacingOverrideOf(context);
  return (
    weight: MediaQuery.boldTextOf(context)
        ? const TextStyle(fontWeight: FontWeight.bold)
        : null,
    spacing: height == null && letters == null && words == null
        ? null
        : TextStyle(height: height, letterSpacing: letters, wordSpacing: words),
    locale: Localizations.maybeLocaleOf(context),
  );
}

/// [span] with [spacing] over the style of each span in it. As in `Text.rich`
/// a weight of its own stays: it sets one part of the text off from the rest.
InlineSpan _spaced(InlineSpan span, TextStyle spacing) =>
    span is! TextSpan || span.runtimeType != TextSpan
    ? span
    : TextSpan(
        text: span.text,
        style: span.style?.merge(spacing),
        locale: span.locale,
        spellOut: span.spellOut,
        children: [
          for (final child in span.children ?? const <InlineSpan>[])
            _spaced(child, spacing),
        ],
      );

@immutable
final class _StyleSlot {
  _StyleSlot(
    this.style,
    this.direction,
    this.scaler,
    this.maxLines,
    this.align,
    this.settings, {
    required this.ellipsis,
  }) : hashCode = Object.hash(
         style,
         direction,
         scaler,
         maxLines,
         align,
         ellipsis,
       ) {
    final shown = style.merge(settings.weight).merge(settings.spacing);
    paragraphStyle = shown.getParagraphStyle(
      textDirection: direction,
      textScaler: scaler,
      textAlign: align,
      maxLines: maxLines,
      ellipsis: ellipsis ? '\u2026' : null,
      locale: settings.locale,
    );
    textStyle = shown.getTextStyle(textScaler: scaler);
  }

  final TextStyle style;
  final TextDirection direction;
  final TextScaler scaler;
  final int? maxLines;
  final TextAlign align;
  final bool ellipsis;
  final _TextSettings settings;
  late final ui.ParagraphStyle paragraphStyle;
  late final ui.TextStyle textStyle;

  bool get boxed => maxLines == 1 && align == TextAlign.start;

  @override
  final int hashCode;

  bool matches(
    TextDirection d,
    TextScaler s,
    int? m,
    TextAlign a,
    _TextSettings settings, {
    required bool ellipsis,
  }) =>
      direction == d &&
      scaler == s &&
      maxLines == m &&
      align == a &&
      this.settings == settings &&
      this.ellipsis == ellipsis;

  @override
  bool operator ==(Object other) =>
      other is _StyleSlot &&
      other.hashCode == hashCode &&
      other.matches(
        direction,
        scaler,
        maxLines,
        align,
        settings,
        ellipsis: ellipsis,
      ) &&
      (identical(other.style, style) || other.style == style);
}

/// A least-recently-used cache of laid-out [MzCachedParagraph] entries owned by
/// a table.
///
/// The owning table configures [capacity] via [MzTablePerformance] and clears
/// cached entries under memory pressure. Both the cache and painting render
/// objects call [MzCachedParagraph.retain]; entries are disposed once every
/// holder calls [MzCachedParagraph.release].
///
/// Extension packages (imported via `package:mz_table/extension.dart`) can
/// share the enclosing table's cache through [MzTextCache.maybeOf] and release
/// unretained one-shot lookups via [MzCachedParagraph.discard].
///
/// ```dart
/// final cache = MzTextCache.maybeOf(context);
/// if (cache != null) {
///   final entry = cache.paragraph(
///     'Label',
///     const TextStyle(fontSize: 13),
///     TextDirection.ltr,
///     TextScaler.noScaling,
///   );
///   entry.paint(canvas, Offset.zero);
///   entry.discard();
/// }
/// ```
///
/// See also:
///
///  * [MzCachedParagraph], the reference-counted paragraph wrapper returned by
///    [paragraph] and [span].
///  * [MzTablePerformance], which configures the table's cache capacity.
final class MzTextCache {
  /// Creates an [MzTextCache] holding at most [capacity] paragraphs.
  ///
  /// [capacity] defaults to `4096` and must be non-negative. Setting [capacity]
  /// to `0` disables caching.
  MzTextCache({int capacity = 4096}) : this._(capacity, _noSettings);

  MzTextCache._(this._capacity, this._settings)
    : assert(_capacity >= 0, 'capacity must be >= 0, got $_capacity');

  final _TextSettings _settings;

  /// This cache if it lays text out as the system's settings around [context]
  /// ask, or a new one in its place.
  ///
  /// The settings are those that `Text` follows too: bold text, line height,
  /// letter and word spacing ([MediaQueryData]), and the locale. They lie over
  /// the style given to [paragraph] and [span]. [context] depends on them.
  @internal
  MzTextCache forContext(BuildContext context) {
    final settings = _settingsOf(context);
    if (settings == _settings) return this;
    dispose();
    return MzTextCache._(_capacity, settings);
  }

  /// Returns the [MzTextCache] of the enclosing table for [context], or `null`
  /// when [context] is not inside a table.
  ///
  /// Registers a dependency on the table's cache instance so [context] rebuilds
  /// only when the cache instance itself changes.
  static MzTextCache? maybeOf(BuildContext context) =>
      MzTableScope.textCacheOf(context);

  /// The maximum number of paragraphs retained in this cache.
  ///
  /// Must be non-negative; `0` disables caching. Reducing [capacity] evicts
  /// least-recently-used entries immediately.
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

  /// Shared pinned-edge gradient painter for all rows using this cache.
  @internal
  final MzPinEdgePainter pinEdges = MzPinEdgePainter();

  /// The number of paragraphs currently stored in this cache.
  int get length => _entries.length;

  /// The cumulative number of [paragraph] and [span] lookups satisfied from the
  /// cache.
  ///
  /// Together with [misses], supports frame profiling and benchmarks. Calling
  /// [clear] does not reset this counter.
  int get hits => _hits;
  int _hits = 0;

  /// The cumulative number of [paragraph] and [span] lookups that required a
  /// fresh paragraph layout.
  ///
  /// Calling [clear] does not reset this counter.
  int get misses => _misses;
  int _misses = 0;

  /// Releases all cached paragraphs and clears cached style slots.
  ///
  /// Paragraphs still retained by an external holder remain alive until that
  /// holder calls [MzCachedParagraph.release].
  void clear() {
    for (final entry in _entries.values) {
      entry.release();
    }
    _entries.clear();
    _slots.clear();
    pinEdges.clear();
  }

  /// Releases all cached paragraphs and clears this cache.
  ///
  /// Equivalent to calling [clear]; calling [dispose] multiple times is
  /// idempotent.
  void dispose() => clear();

  void _evictOldest() => _entries.remove(_entries.keys.first)!.release();

  /// Returns a cached [MzCachedParagraph] for plain [text] formatted with
  /// [style], [direction], and [scaler].
  ///
  /// The system's settings for text (bold text, line height, letter and word
  /// spacing) lie over [style], as `Text` lays them over its own.
  ///
  /// By default, lays out a single unbounded line ([width] = [double.infinity],
  /// [maxLines] = `1`, [ellipsis] = `false`, [textAlign] = [TextAlign.start]).
  /// Single start-aligned lines that fit within a new [width] reuse their
  /// cached layout without re-laying out.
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

  /// Returns a cached [MzCachedParagraph] for rich [span] formatted with base
  /// [style], [direction], and [scaler].
  ///
  /// Accepts the same layout constraints as [paragraph].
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

  /// Returns the cached glyph of [icon] at [size] in [color].
  ///
  /// Like `Icon`, it follows no setting for text.
  @internal
  MzCachedParagraph glyph(
    IconData icon,
    double size,
    Color? color,
    TextDirection direction,
  ) => _lookUp(
    String.fromCharCode(icon.codePoint),
    _slotOf(
      TextStyle(
        inherit: false,
        color: color ?? const Color(0xFF000000),
        fontSize: size,
        height: 1,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        fontFamilyFallback: icon.fontFamilyFallback,
      ),
      direction,
      TextScaler.noScaling,
      1,
      TextAlign.start,
      false,
      _noSettings,
    ),
    double.infinity,
  );

  _StyleSlot _slotOf(
    TextStyle style,
    TextDirection direction,
    TextScaler scaler,
    int? maxLines,
    TextAlign align,
    bool ellipsis, [
    _TextSettings? settings,
  ]) {
    settings ??= _settings;
    for (var i = 0; i < _slots.length; i++) {
      final slot = _slots[i];
      if (slot.matches(
            direction,
            scaler,
            maxLines,
            align,
            settings,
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
      settings,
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

  static bool _containsWidgetSpan(InlineSpan span) {
    var found = false;
    span.visitChildren((child) {
      if (child is WidgetSpan) {
        found = true;
        return false;
      }
      return true;
    });
    return found;
  }

  static ui.Paragraph _layout(_Key key) {
    final slot = key.slot;
    final builder = ui.ParagraphBuilder(slot.paragraphStyle)
      ..pushStyle(slot.textStyle);
    switch (key.text) {
      case final String text:
        builder.addText(mzHoldMinus(text, slot.direction));
      case final InlineSpan span:
        if (_containsWidgetSpan(span)) {
          throw ArgumentError(
            'MzColumn.richText does not support WidgetSpan children because '
            'painted text cells lay out a dart:ui Paragraph without child '
            'widgets. Use MzColumn.cellBuilder to render inline widgets.',
          );
        }
        // The matches of a search make a span of the text.
        if (slot.direction == TextDirection.rtl &&
            span
                .toPlainText(includeSemanticsLabels: false)
                .startsWith(_beforeMinus)) {
          builder.addText('\u200e');
        }
        final spacing = slot.settings.spacing;
        (spacing == null ? span : _spaced(span, spacing)).build(
          builder,
          textScaler: slot.scaler,
        );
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
