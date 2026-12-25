/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
library;

import 'dart:collection' show HashSet;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/pinning/mz_pin_shadow.dart';
import 'package:mz_table/src/rendering/mz_row_cell.dart'
    show MzRowCell, MzRowCellText;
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

final class _SharedParagraph {
  _SharedParagraph(this.paragraph);
  final ui.Paragraph paragraph;
  int refs = 0;

  void release() {
    assert(refs > 0, 'shared paragraph released more often than retained');
    if (--refs == 0) paragraph.dispose();
  }
}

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
  MzCachedParagraph._(ui.Paragraph p, _Key key)
    : _paragraph = p,
      layoutWidth = key.width,
      exactWidth = p.longestLine,
      width = p.longestLine.ceilToDouble(),
      exceeded = p.didExceedMaxLines,
      height = p.height,
      boxed = key.slot.boxed,
      _rtl = key.slot.direction == .rtl;

  MzCachedParagraph._slice(
    _SharedParagraph s,
    double w,
    this.height,
    this._sliceTop,
    this._owner,
    this._sliceText,
    this._sliceSlot,
  ) : _paragraph = s.paragraph,
      layoutWidth = .infinity,
      exactWidth = w,
      width = w.ceilToDouble(),
      exceeded = false,
      boxed = true,
      _rtl = false,
      _shared = s {
    s.refs++;
  }

  /// The underlying laid-out [ui.Paragraph] ready for painting.
  ///
  /// Must not be laid out again after creation.
  ui.Paragraph get paragraph => _paragraph;
  ui.Paragraph _paragraph;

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
  bool get blank => _blank ??=
      exceeded &&
      (exactWidth <= 0 ||
          ((exactWidth > layoutWidth || exactWidth <= height) &&
              _hasNoPaintedLine()));
  bool? _blank;

  bool _hasNoPaintedLine() {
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
  _SharedParagraph? _shared;
  double _sliceTop = 0;
  MzTextCache? _owner;
  String? _sliceText;
  MzTextStyleSlot? _sliceSlot;
  int _slicePaints = 0;
  int _holders = 0;

  /// Increments the reference count, keeping [paragraph] alive until a matching
  /// [release] call.
  void retain() => _holders++;

  void _drop() => _shared != null ? _shared!.release() : _paragraph.dispose();

  /// Decrements the reference count and disposes [paragraph] when the last
  /// holder releases it.
  void release() {
    assert(_holders > 0, 'released more often than retained');
    if (--_holders == 0) _drop();
  }

  /// Disposes [paragraph] immediately if no holder has retained it.
  void discard() {
    if (_holders == 0) _drop();
  }

  /// Paints [paragraph] onto [canvas] with the top-start corner of its text box
  /// at [offset].
  void paint(Canvas canvas, Offset offset) {
    if (_shared != null) {
      if (++_slicePaints >= 5 && (_owner?._tryPromote(this, canvas) ?? false)) {
        return canvas.drawParagraph(_paragraph, offset);
      }
      canvas
        ..save()
        ..clipRect(
          .fromLTWH(offset.dx - 1, offset.dy, width + 2, height),
          doAntiAlias: false,
        )
        ..drawParagraph(_paragraph, offset.translate(0, -_sliceTop))
        ..restore();
      return;
    }
    final s = start;
    canvas.drawParagraph(_paragraph, s == 0 ? offset : offset.translate(-s, 0));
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
    : hashCode = slot.boxed
          ? text.hashCode ^ (slot.hashCode * 31)
          : (text.hashCode ^ (slot.hashCode * 31)) ^ (width.hashCode * 0x1f1f);

  final Object text;
  final MzTextStyleSlot slot;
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

typedef _SlotKey = (
  TextDirection,
  TextScaler,
  int?,
  TextAlign,
  bool,
  _TextSettings,
);

/// Cached style slot combining resolved `ui.ParagraphStyle` and `ui.TextStyle`.
@internal
@immutable
final class MzTextStyleSlot {
  MzTextStyleSlot._(this.style, this._k) : hashCode = Object.hash(style, _k) {
    final (dir, sc, maxL, align, ell, st) = _k;
    _shown = style.merge(st.weight).merge(st.spacing);
    paragraphStyle = _shown.getParagraphStyle(
      textDirection: dir,
      textScaler: sc,
      textAlign: align,
      maxLines: maxL,
      ellipsis: ell ? '\u2026' : null,
      locale: st.locale,
    );
    textStyle = _shown.getTextStyle(textScaler: sc);
  }

  final TextStyle style;
  final _SlotKey _k;
  late final TextStyle _shown;
  late final ui.ParagraphStyle paragraphStyle;
  late final ui.TextStyle textStyle;
  late final ui.ParagraphStyle batchParagraphStyle = _shown.getParagraphStyle(
    textDirection: _k.$1,
    textScaler: _k.$2,
    textAlign: _k.$4,
    locale: _k.$6.locale,
  );

  TextDirection get direction => _k.$1;
  TextScaler get scaler => _k.$2;
  _TextSettings get _settings => _k.$6;
  bool get boxed => _k.$3 == 1 && _k.$4 == .start;

  @override
  final int hashCode;

  @override
  bool operator ==(Object other) =>
      other is MzTextStyleSlot &&
      other.hashCode == hashCode &&
      other._k == _k &&
      (identical(other.style, style) || other.style == style);
}

/// Receiver for shared table-wide row signals dispatched by [MzRowSignalHub].
@internal
abstract interface class MzRowSignalTarget {
  /// Handles shared signal [kind] (`1..4`).
  void onRowSignal(int kind);

  /// Invalidates cached cell layouts when system fonts change.
  void systemFontsDidChange();
}

/// Tuple of shared table listenables multiplexed by [MzRowSignalHub].
@internal
typedef MzRowSignals = (
  Listenable,
  Listenable?,
  Listenable?,
  Listenable?,
  Listenable?,
  Listenable?,
);

/// Multiplexes shared table listenables across mounted rows in O(1).
@internal
final class MzRowSignalHub {
  final _groups =
      <MzRowSignals, (Set<MzRowSignalTarget>, List<VoidCallback>)>{};

  /// Attaches [row] to the shared listener group for [src].
  void attach(MzRowSignalTarget row, MzRowSignals src) {
    final g = _groups.putIfAbsent(src, () {
      final rows = HashSet<MzRowSignalTarget>.identity();
      void send(int k) {
        for (final r in rows) {
          k == 0 ? r.systemFontsDidChange() : r.onRowSignal(k);
        }
      }

      final fns = [for (var i = 0; i < 5; i++) () => send(i)];
      _bind(src, fns, true);
      return (rows, fns);
    });
    g.$1.add(row);
  }

  /// Detaches [row] from [src], unsubscribing when its group empties.
  void detach(MzRowSignalTarget row, MzRowSignals src) {
    final g = _groups[src];
    if (g == null || !g.$1.remove(row) || g.$1.isNotEmpty) return;
    _bind(src, g.$2, false);
    _groups.remove(src);
  }

  /// Unsubscribes all shared listenables and clears attached rows.
  void dispose() {
    for (final MapEntry(key: s, value: (_, fns)) in _groups.entries) {
      _bind(s, fns, false);
    }
    _groups.clear();
  }

  static void _bind(MzRowSignals s, List<VoidCallback> fns, bool add) {
    final f = PaintingBinding.instance.systemFonts;
    final ls = [f, s.$1, s.$2, s.$3, s.$4, s.$5, s.$6];
    const kinds = [0, 1, 1, 1, 2, 3, 4];
    for (var i = 0; i < 7; i++) {
      final fn = fns[kinds[i]];
      add ? ls[i]?.addListener(fn) : ls[i]?.removeListener(fn);
    }
  }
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
    final h = MediaQuery.maybeLineHeightScaleFactorOverrideOf(context);
    final l = MediaQuery.maybeLetterSpacingOverrideOf(context);
    final w = MediaQuery.maybeWordSpacingOverrideOf(context);
    final settings = (
      weight: MediaQuery.boldTextOf(context)
          ? const TextStyle(fontWeight: FontWeight.bold)
          : null,
      spacing: h == null && l == null && w == null
          ? null
          : TextStyle(height: h, letterSpacing: l, wordSpacing: w),
      locale: Localizations.maybeLocaleOf(context),
    );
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
  final _slots = <MzTextStyleSlot>[];
  static const int _maxStyleSlots = 16;
  int _promoteCanvasId = 0;
  int _promoteBudget = 0;

  /// Number of newly laid-out plain data rows awaiting first paint since the
  /// last table paint pass; triggers table-wide cold-burst text batching.
  @internal
  int coldUnlaidRows = 0;

  /// Table-scoped last-hit memo for `RenderMzTableRow.preMountCells`.
  @internal
  Object? preMountMemo;

  /// Shared pinned-edge gradient painter for all rows using this cache.
  @internal
  final MzPinEdgePainter pinEdges = MzPinEdgePainter();

  /// Shared O(1) signal dispatcher for mounted rows of this table.
  @internal
  final MzRowSignalHub rowHub = MzRowSignalHub();

  /// Shared cell buckets for pinned-row painting across rows of this table.
  @internal
  final List<List<MzRowCell>> pinBuckets = [for (var i = 0; i < 6; i++) []];

  /// Shared scratch buffer for row-batched plain-text prewarming.
  @internal
  final List<(MzRowCell, String, double, EdgeInsets, double, double)> batchBuf =
      [];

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
    for (final b in pinBuckets) {
      b.clear();
    }
  }

  /// Releases all cached paragraphs and clears this cache.
  ///
  /// Equivalent to calling [clear]; calling [dispose] multiple times is
  /// idempotent.
  void dispose() {
    clear();
    rowHub.dispose();
  }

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

  /// Returns the cached single-line ellipsized plain-text style slot for
  /// [style], [direction], and [scaler].
  @internal
  MzTextStyleSlot plainSlotOf(
    TextStyle style,
    TextDirection direction,
    TextScaler scaler,
  ) => _slotOf(style, direction, scaler, 1, .start, true);

  MzCachedParagraph _touch(_Key key, MzCachedParagraph kept) {
    _hits++;
    if (_entries.length >= _capacity) {
      _entries.remove(key);
      _entries[key] = kept;
    }
    return kept;
  }

  /// Returns a cached single-line non-overflowing paragraph for [text] if one
  /// already serves [width], bumping hit stats without laying out.
  @internal
  MzCachedParagraph? lookupPlainHit(
    String text,
    MzTextStyleSlot slot,
    double width,
  ) {
    final key = _Key(text, slot, width);
    final kept = _entries[key];
    return kept != null && !kept.exceeded && kept._serves(width)
        ? _touch(key, kept)
        : null;
  }

  bool _tryPromote(MzCachedParagraph e, Canvas canvas) {
    final cid = identityHashCode(canvas);
    if (cid != _promoteCanvasId) {
      _promoteCanvasId = cid;
      _promoteBudget = 96;
    }
    if (_promoteBudget <= 0) return false;
    final (text, slot) = (e._sliceText, e._sliceSlot);
    if (text == null || slot == null) return false;
    _promoteBudget--;
    final p =
        (ui.ParagraphBuilder(slot.paragraphStyle)
              ..pushStyle(slot.textStyle)
              ..addText(text))
            .build()
          ..layout(const ui.ParagraphConstraints(width: .infinity));
    e._shared!.release();
    e
      .._paragraph = p
      .._shared = e._owner = e._sliceText = e._sliceSlot = null
      .._sliceTop = 0;
    return true;
  }

  /// Lays out [batchBuf] in deduplicated multiline [ui.Paragraph] chunks for
  /// [slot], caching each fitting line as a shared slice and attaching it
  /// directly to its cell.
  @internal
  void prewarmPlainBatch(MzTextStyleSlot slot) {
    final total = batchBuf.length;
    if (total < 2 || _capacity == 0 || slot.direction != .ltr) return;
    _promoteBudget = 0;
    for (var pos = 0; pos < total;) {
      final idxOf = <String, int>{};
      final map = <int>[];
      final chunk = <(MzRowCell, String, double, EdgeInsets, double, double)>[];
      final sb = StringBuffer();
      var n = 0;
      for (; pos < total; pos++) {
        final item = batchBuf[pos];
        var idx = idxOf[item.$2];
        if (idx == null) {
          if (n >= 64) break;
          idx = idxOf[item.$2] = n++;
          if (idx > 0) sb.write('\n');
          sb.write(item.$2);
        }
        map.add(idx);
        chunk.add(item);
      }
      if (n == 0) break;
      final ui.Paragraph p;
      final List<ui.LineMetrics> lines;
      try {
        p =
            (ui.ParagraphBuilder(slot.batchParagraphStyle)
                  ..pushStyle(slot.textStyle)
                  ..addText(sb.toString()))
                .build()
              ..layout(const ui.ParagraphConstraints(width: .infinity));
        lines = p.computeLineMetrics();
      } on Object {
        continue;
      }
      if (lines.length != n) {
        p.dispose();
        continue;
      }
      final (s, base0) = (_SharedParagraph(p), lines[0].baseline);
      var stored = 0;
      for (var i = 0; i < chunk.length; i++) {
        final (cell, txt, w, pad, ax, ay) = chunk[i];
        final l = lines[map[i]];
        if (l.width.ceilToDouble() > w) continue;
        final k = _Key(txt, slot, .infinity);
        var e = _entries[k];
        if (e == null || e.exceeded || !e._serves(w)) {
          _entries.remove(k)?.release();
          while (_entries.length >= _capacity) {
            _evictOldest();
          }
          e = _entries[k] = MzCachedParagraph._slice(
            s,
            l.width,
            l.height,
            l.baseline - base0,
            this,
            txt,
            slot,
          )..retain();
          stored++;
        }
        cell.laidOut = MzRowCellText(
          e..retain(),
          pad.left + (w - e.exactWidth) * (ax + 1) * 0.5,
          pad,
          ay,
          cut: false,
        );
      }
      stored > 0 ? _misses++ : p.dispose();
    }
  }

  /// Returns a cached single-line ellipsized plain paragraph for [text] using
  /// an already-resolved [slot], skipping style-slot lookup.
  @internal
  MzCachedParagraph lookUpPlainSlot(
    String text,
    MzTextStyleSlot slot,
    double width,
  ) => _lookUp(text, slot, width, allowSlice: true);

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
    TextDirection dir,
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
      dir,
      .noScaling,
      1,
      .start,
      false,
      _noSettings,
    ),
    .infinity,
  );

  MzTextStyleSlot _slotOf(
    TextStyle style,
    TextDirection dir,
    TextScaler sc,
    int? maxLines,
    TextAlign align,
    bool ellipsis, [
    _TextSettings? st,
  ]) {
    final k = (dir, sc, maxLines, align, ellipsis, st ?? _settings);
    for (var i = 0; i < _slots.length; i++) {
      final s = _slots[i];
      if (s._k == k && (identical(s.style, style) || s.style == style)) {
        if (i > 0) {
          _slots
            ..removeAt(i)
            ..insert(0, s);
        }
        return s;
      }
    }
    final slot = MzTextStyleSlot._(style, k);
    if (_slots.length >= _maxStyleSlots) _slots.removeLast();
    _slots.insert(0, slot);
    return slot;
  }

  MzCachedParagraph _lookUp(
    Object text,
    MzTextStyleSlot slot,
    double width, {
    bool allowSlice = false,
  }) {
    final key = _Key(text, slot, width);
    final kept = _entries[key];
    if (kept != null) {
      if ((allowSlice || kept._shared == null) && kept._serves(width)) {
        return _touch(key, kept);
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
    final b = ui.ParagraphBuilder(slot.paragraphStyle)
      ..pushStyle(slot.textStyle);
    switch (key.text) {
      case final String text:
        b.addText(mzHoldMinus(text, slot.direction));
      case final InlineSpan span:
        if (!span.visitChildren((c) => c is! WidgetSpan)) {
          throw ArgumentError(
            'MzColumn.richText does not support WidgetSpan children because '
            'painted text cells lay out a dart:ui Paragraph without child '
            'widgets. Use MzColumn.cellBuilder to render inline widgets.',
          );
        }
        if (slot.direction == .rtl &&
            span
                .toPlainText(includeSemanticsLabels: false)
                .startsWith(_beforeMinus)) {
          b.addText('\u200e');
        }
        final sp = slot._settings.spacing;
        (sp == null ? span : _spaced(span, sp)).build(
          b,
          textScaler: slot.scaler,
        );
    }
    final p = b.build()..layout(ui.ParagraphConstraints(width: key.width));
    if (key.width == .infinity && slot.direction == .rtl) {
      p.layout(ui.ParagraphConstraints(width: p.longestLine.ceilToDouble()));
    }
    return p;
  }
}
