/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'package:flutter/foundation.dart';

/// The role of a row of an [MzSliver]: an item, a group header or a
/// group footer, and the group level it sits at.
///
/// Groups come from order and levels, like headings in a document: a
/// header at level `L` opens a group, every following row belongs to the
/// nearest open header whose level is lower than its own, and a later
/// header at level `L` or lower closes it. A list without headers never
/// needs a kind: every row is an [item].
///
/// ```text
///   header(level: 0)   Fruits
///   header(level: 1)     Apples
///   item                   Gala          ← in Apples
///   item                   Fuji          ← in Apples
///   itemAt(1)            Pear            ← in Fruits, after its sub-group
///   footer(level: 0)   2 kinds           ← closes Fruits
/// ```
///
/// Every constructor is const: a builder that knows its levels at compile
/// time allocates nothing, and one that does not makes one small object
/// per call, as a `Color` or an `EdgeInsets` would.
///
/// This is a class rather than an enum so that new roles can be added
/// without breaking code; compare kinds with [isItem], [isHeader],
/// [isFooter] or `==`.
@immutable
final class MzSliverItemKind {
  const MzSliverItemKind._(this._role, this._level, this.pinned);

  /// A header: starts a group at [level] (0 is the top level). Its parent
  /// group is the nearest open header with a lower level.
  ///
  /// A [pinned] header sticks to the leading edge of the viewport while its
  /// group scrolls through; one that is not pinned scrolls with the rows
  /// but still opens a group (for section decorations, spacing and drags).
  const MzSliverItemKind.header({required int level, this.pinned = true})
    : assert(level >= 0 && level <= _maxLevel, 'level must be in 0..32767'),
      _role = _kHeader,
      _level = level;

  /// A footer: closes the open group at [level] and, when [pinned], pins to
  /// the trailing edge of the viewport while that group is in view.
  ///
  /// A pinned footer's group header must be pinned too (debug-checked).
  /// With no open header at [level], the footer is a top-level footer: it
  /// pins while the whole list is in view.
  ///
  /// A footer that is not [pinned] scrolls with the rows, like an item, but
  /// still closes its group: it is the group's footer for section spacing
  /// (`MzSectionSpacing.beforeFooter`) and decorations
  /// (`MzSectionDecoration.includeFooter`), and it may close a header that
  /// does not pin. It costs the pinning nothing.
  const MzSliverItemKind.footer({required int level, this.pinned = true})
    : assert(level >= 0 && level <= _maxLevel, 'level must be in 0..32767'),
      _role = _kFooter,
      _level = level;

  /// A row at [level]: it belongs to the nearest open header whose level is
  /// lower than [level], so it can follow sub-groups of its own group.
  /// `itemAt(0)` is a top-level row whatever headers precede it.
  const MzSliverItemKind.itemAt(int level)
    : assert(level >= 0 && level <= _maxLevel, 'level must be in 0..32767'),
      _role = _kItem,
      _level = level,
      pinned = false;

  /// A row in the nearest open group above it.
  static const MzSliverItemKind item = MzSliverItemKind._(_kItem, null, false);

  static const int _kItem = 0;
  static const int _kHeader = 1;
  static const int _kFooter = 2;
  static const int _maxLevel = 32767;

  final int _role;
  final int? _level;

  /// Whether a header sticks to the leading edge, or a footer to the
  /// trailing edge. Items never do.
  final bool pinned;

  /// Whether this is an item ([item] or [MzSliverItemKind.itemAt]).
  bool get isItem => _role == _kItem;

  /// Whether this is a header, pinned or not.
  bool get isHeader => _role == _kHeader;

  /// Whether this is a footer.
  bool get isFooter => _role == _kFooter;

  /// The group level, or null for [item] (which joins the nearest open
  /// group whatever its level).
  int? get level => _level;

  @override
  bool operator ==(Object other) =>
      other is MzSliverItemKind &&
      other._role == _role &&
      other._level == _level &&
      other.pinned == pinned;

  @override
  int get hashCode => Object.hash(_role, _level, pinned);

  @override
  String toString() => switch (_role) {
    _kHeader => 'MzSliverItemKind.header(level: $_level, pinned: $pinned)',
    _kFooter => 'MzSliverItemKind.footer(level: $_level, pinned: $pinned)',
    _ when _level == null => 'MzSliverItemKind.item',
    _ => 'MzSliverItemKind.itemAt($_level)',
  };
}
