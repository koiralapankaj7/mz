/// @docImport 'package:flutter/painting.dart';
/// @docImport 'package:mz_slivers/src/data/mz_sliver_child_delegate.dart';
/// @docImport 'package:mz_slivers/src/widgets/section_decoration.dart';
/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'package:flutter/foundation.dart';

/// The structural role and nesting level of a row in an [MzSliver].
///
/// Groups derive from order and levels like headings in a document: a header
/// at level `L` opens a group, each following row belongs to the nearest open
/// header with a strictly lower level, and a subsequent header at level `L` or
/// lower closes it. Flat lists need no custom kinds because every item
/// defaults to [item].
///
/// ```text
///   header(level: 0)   Fruits
///   header(level: 1)     Apples
///   item                   Gala          <- in Apples
///   item                   Fuji          <- in Apples
///   itemAt(1)            Pear            <- in Fruits, after its sub-group
///   footer(level: 0)   2 kinds           <- closes Fruits
/// ```
///
/// Every constructor is `const`, so callers whose levels are known at compile
/// time allocate nothing. Compare kinds with [isItem], [isHeader], [isFooter],
/// or `==`.
///
/// See also:
///
/// * [MzSliverChildDelegate.kindOf], which returns the kind for each index.
/// * [MzSliverGroup], [MzSliverHeader], and [MzSliverFooter], declarative
///   equivalents for [MzSliver.list].
@immutable
final class MzSliverItemKind {
  const MzSliverItemKind._(this._role, this._level, this.pinned)
    : closes = null;

  /// Creates a group header [MzSliverItemKind] opening a section at [level].
  ///
  /// [level] must be in `0..32767` (`0` is the outermost level). Its parent
  /// section is the nearest open header with a strictly lower level.
  ///
  /// When [pinned] is `true` (the default), the header sticks to the leading
  /// edge of the viewport while its section scrolls through, as long as the
  /// pinned rows leave some of the viewport free: a header that would take the
  /// last of it scrolls with its rows, and so do the deeper ones. When `false`,
  /// the header scrolls with the rows while still opening a section for
  /// [MzSectionDecoration], [MzSectionSpacing], and section drags.
  ///
  /// The header ends the open sections at [level] and deeper, or from [closes]
  /// on (`0..level`). So one that stacks by its [level] under other headers of
  /// a section can follow a nested section it is no part of:
  ///
  /// ```text
  ///   header(level: 0)              Fruits
  ///   header(level: 1)                Apples
  ///   item                              Gala
  ///   header(level: 2)                Prices   <- in Apples
  ///   header(level: 2, closes: 1)     Totals   <- in Fruits, after Apples
  /// ```
  const MzSliverItemKind.header({
    required int level,
    this.pinned = true,
    this.closes,
  }) : assert(level >= 0 && level <= _maxLevel, 'level must be in 0..32767'),
       assert(
         closes == null || closes >= 0 && closes <= level,
         'closes must be in 0..level',
       ),
       _role = _kHeader,
       _level = level;

  /// Creates a group footer [MzSliverItemKind] closing the open section at
  /// [level].
  ///
  /// [level] must be in `0..32767`. When [pinned] is `true` (the default), the
  /// footer sticks to the trailing edge of the viewport while its section is
  /// in view; a pinned footer's matching section header must also be pinned
  /// (asserted in debug builds). With no open header at [level], the footer
  /// acts as a top-level footer pinned while the entire sliver is in view. One
  /// that would take the last free space below the pinned headers scrolls with
  /// its rows, and so do the deeper ones. The headers of its own section count
  /// at their full extents, also before they are pinned, so a footer that fits
  /// does not go and come back as they arrive.
  ///
  /// When [pinned] is `false`, the footer scrolls with the rows while still
  /// closing its section for [MzSectionSpacing.beforeFooter] and
  /// [MzSectionDecoration.includeFooter] at zero pinning cost.
  ///
  /// With [closes] (`0..level`), the footer first ends the open sections from
  /// that level on, so it is not the footer of a nested section right above it.
  const MzSliverItemKind.footer({
    required int level,
    this.pinned = true,
    this.closes,
  }) : assert(level >= 0 && level <= _maxLevel, 'level must be in 0..32767'),
       assert(
         closes == null || closes >= 0 && closes <= level,
         'closes must be in 0..level',
       ),
       _role = _kFooter,
       _level = level;

  /// Creates a plain item [MzSliverItemKind] placed explicitly at [level].
  ///
  /// [level] must be in `0..32767`. The row joins the nearest open header
  /// whose level is strictly lower than [level], allowing rows to follow
  /// nested sub-groups of their parent section. `MzSliverItemKind.itemAt(0)`
  /// always belongs to the top level regardless of preceding headers.
  const MzSliverItemKind.itemAt(int level)
    : assert(level >= 0 && level <= _maxLevel, 'level must be in 0..32767'),
      _role = _kItem,
      _level = level,
      pinned = false,
      closes = null;

  /// A plain row belonging to the nearest open section above it.
  static const MzSliverItemKind item = MzSliverItemKind._(_kItem, null, false);

  static const int _kItem = 0;
  static const int _kHeader = 1;
  static const int _kFooter = 2;
  static const int _maxLevel = 32767;

  final int _role;
  final int? _level;

  /// Whether a header sticks to the leading edge or a footer sticks to the
  /// trailing edge of the viewport.
  ///
  /// Always `false` for plain items ([item] and [MzSliverItemKind.itemAt]).
  final bool pinned;

  /// The level from which on this header or footer ends the open sections
  /// before it takes its place, or `null` for what its [level] ends.
  ///
  /// Always `null` for items.
  final int? closes;

  /// The level from which on this row ends the open sections, or `null` for
  /// [item], which ends none.
  @internal
  int? get endsFrom => closes ?? (isFooter ? _level! + 1 : _level);

  /// Whether this kind represents a plain item ([item] or
  /// [MzSliverItemKind.itemAt]).
  bool get isItem => _role == _kItem;

  /// Whether this kind represents a section header, whether pinned or not.
  bool get isHeader => _role == _kHeader;

  /// Whether this kind represents a section footer, whether pinned or not.
  bool get isFooter => _role == _kFooter;

  /// The nesting level of this row, or `null` for [item] (which joins the
  /// nearest open section regardless of depth).
  int? get level => _level;

  @override
  bool operator ==(Object other) =>
      other is MzSliverItemKind &&
      other._role == _role &&
      other._level == _level &&
      other.pinned == pinned &&
      other.closes == closes;

  @override
  int get hashCode => Object.hash(_role, _level, pinned, closes);

  @override
  String toString() {
    if (isItem) {
      return 'MzSliverItemKind.${_level == null ? 'item' : 'itemAt($_level)'}';
    }
    final closing = closes == null ? '' : ', closes: $closes';
    return 'MzSliverItemKind.${isHeader ? 'header' : 'footer'}'
        '(level: $_level, pinned: $pinned$closing)';
  }
}
