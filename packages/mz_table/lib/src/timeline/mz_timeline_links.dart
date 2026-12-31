// Dependency lines between timeline bars, drawn over the rows (built by
// the table's foregroundBuilder). The rows are placed by index (rowOf)
// at actual laid-out row geometry (falling back to rowExtent) and the
// rows' scroll; bars come from the timeline column and follow its drag
// preview. Conflicting lines turn red and dash, and lines can be clicked.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzLazySemanticsMixin;
import 'package:mz_table/extension.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart'
    show RenderMzTableNode;
import 'package:mz_table/src/rendering/render_mz_table_row.dart'
    show mzVisitPainted;
import 'package:mz_table/src/rows/mz_table_row_shape.dart' show mzHovers;
import 'package:mz_table/src/timeline/mz_time_scale.dart';
import 'package:mz_table/src/timeline/mz_timeline.dart';
import 'package:mz_table/src/timeline/mz_timeline_bar.dart';
import 'package:mz_table/src/timeline/mz_timeline_cell.dart';
import 'package:mz_table/src/timeline/mz_timeline_controller.dart';
import 'package:mz_table/src/timeline/mz_timeline_editing.dart';
import 'package:mz_table/src/timeline/mz_timeline_localizations.dart';
import 'package:mz_table/src/timeline/mz_timeline_painter.dart';
import 'package:mz_table/src/timeline/mz_timeline_semantics.dart';
import 'package:mz_table/src/timeline/mz_timeline_theme.dart';

/// Which ends of two bars a dependency joins.
enum MzTimelineLinkType {
  /// The second starts after the first finishes (the usual "blocks").
  finishToStart,

  /// The second starts after the first starts.
  startToStart,

  /// The second finishes after the first finishes.
  finishToFinish,

  /// The second finishes after the first starts.
  startToFinish;

  /// Whether the line leaves the first bar at its end.
  bool get fromEnd => this == finishToStart || this == finishToFinish;

  /// Whether the line enters the second bar at its end.
  bool get toEnd => this == finishToFinish || this == startToFinish;
}

/// A dependency between the bars of two rows, by the rows' keys (the
/// table's `rowKey`, as `MzTimelineEditing.onLinkCreated` reports them).
@immutable
class MzTimelineLink with Diagnosticable {
  /// Creates a dependency of [to] on [from].
  const MzTimelineLink({
    required this.from,
    required this.to,
    this.type = MzTimelineLinkType.finishToStart,
    this.critical = false,
    this.color,
  });

  /// The key of the row that comes first.
  final Object from;

  /// The key of the row that waits.
  final Object to;

  /// Which ends the line joins.
  final MzTimelineLinkType type;

  /// Whether the link is on the critical path (drawn wider, in
  /// [MzTimelineThemeData.linkCriticalColor]).
  final bool critical;

  /// The line's colour when the dates fit; [MzTimelineThemeData.linkColor]
  /// when null.
  final Color? color;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTimelineLink &&
          other.from == from &&
          other.to == to &&
          other.type == type &&
          other.critical == critical &&
          other.color == color;

  @override
  int get hashCode => Object.hash(from, to, type, critical, color);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<Object>('from', from))
      ..add(DiagnosticsProperty<Object>('to', to))
      ..add(
        EnumProperty<MzTimelineLinkType>(
          'type',
          type,
          defaultValue: MzTimelineLinkType.finishToStart,
        ),
      )
      ..add(FlagProperty('critical', value: critical, ifTrue: 'critical'))
      ..add(ColorProperty('color', color, defaultValue: null));
  }
}

/// Signature of [MzTimelineLinks.onLinkTap]: [link]'s line was clicked at
/// [position], a global position.
typedef MzTimelineLinkCallback = void Function(
  MzTimelineLink link,
  Offset position,
);

/// See [MzTimelineLinks.rowOf].
typedef MzTimelineRowOf = ({int index, DateTime start, DateTime end})? Function(
  Object key,
);

/// Draws [links] between the bars of a timeline column; build it in the
/// table's `foregroundBuilder`:
///
/// ```dart
/// MzTimeline(
///   child: Builder(
///     builder: (context) => MzTable.builder(
///       rowCount: issues.length,
///       rowKey: (i) => issues[i].key,
///       itemExtent: 40,
///       columns: [
///         ...,
///         MzTimeline.column(controller: MzTimeline.of(context), barOf: ...),
///       ],
///       foregroundBuilder: (context) => MzTimelineLinks(
///         links: links,
///         rowOf: (key) => switch (indexOf[key]) {
///           final i? => (
///             index: i,
///             start: issues[i].start,
///             end: issues[i].end,
///           ),
///           null => null,
///         },
///         rowExtent: 40,
///       ),
///     ),
///   ),
/// );
/// ```
///
/// It draws the timeline column [columnId] of the table it is in, the
/// timeline of [controller] (the [MzTimeline] around it when null). The
/// lines keep off the pinned columns.
///
/// The table owns no data, so the lines place a row by what [rowOf] says
/// of its key (its index among the rows, at laid-out row geometry or
/// [rowExtent], moved by the rows' scroll) and read its bar from the
/// timeline column (its drag preview while it is dragged); [rowOf]'s dates
/// stand in when the table shows no such column. Rows above or below the
/// view are placed the same way, so a dependency on a row far away still
/// shows where it leads.
///
/// The lines repaint on their own layer as the table scrolls and bars are
/// dragged, without repainting the rows. Only links intersecting the
/// visible vertical viewport are routed on zoom, rebuild, or scroll.
///
/// A line whose dates don't fit (for [MzTimelineLinkType.finishToStart],
/// the second bar starting before the first ends) uses
/// [MzTimelineThemeData.linkConflictColor] with a dashed stroke. A line
/// being drawn from a bar's dot (`MzTimelineEditing.onLinkCreated`)
/// follows the pointer.
class MzTimelineLinks extends LeafRenderObjectWidget {
  /// Creates the dependency lines.
  const MzTimelineLinks({
    required this.links,
    required this.rowExtent,
    this.rowOf,
    this.controller,
    this.columnId = MzTimeline.columnId,
    this.style,
    this.onLinkTap,
    super.key,
  }) : assert(rowExtent > 0 && rowExtent < double.infinity, 'rowExtent');

  /// The timeline; null for the [MzTimeline] around the lines.
  final MzTimelineController? controller;

  /// The id of the timeline column the lines join.
  final Object columnId;

  MzTimelineController _controllerOf(BuildContext context) {
    final controller = this.controller ?? MzTimeline.maybeOf(context);
    if (controller == null) {
      throw FlutterError.fromParts([
        ErrorSummary('MzTimelineLinks found no timeline.'),
        ErrorDescription(
          'Without a controller, MzTimelineLinks draws the timeline of the '
          'MzTimeline around it.',
        ),
        ErrorHint(
          'Put the table under an MzTimeline, or give the lines the '
          "timeline column's controller.",
        ),
      ]);
    }
    return controller;
  }

  /// The dependencies.
  final List<MzTimelineLink> links;

  /// How the lines look, merged over the style in scope
  /// ([MzTimelineThemeData.of]): its null fields follow the theme.
  final MzTimelineThemeData? style;

  /// A line was clicked (for example to show or remove the dependency);
  /// the global position of the click. Null lets clicks through.
  final MzTimelineLinkCallback? onLinkTap;

  /// Where the row with a key is shown (its index among the table's
  /// rows) and its bar's dates, or null when it isn't shown or has no
  /// bar. Null: a key is its row's index (a table with no `rowKey`, whose
  /// edits name rows by index).
  ///
  /// Asked lazily for visible rows when the table rebuilds, and only lines
  /// whose bars moved are routed again; scrolling asks nothing for already
  /// routed rows.
  final MzTimelineRowOf? rowOf;

  /// The rows' fixed height, used when variable layout geometry is absent.
  final double rowExtent;

  /// The bars of the timeline column of the table the lines are in.
  Object? Function(int row)? _barOf(BuildContext context) =>
      MzSliverTable.maybePlanOf(context)?.columnById(columnId)?.value;

  static bool _isVariableTable(MzSliverTable? table) =>
      table != null &&
      (table.itemExtentBuilder != null ||
          table.itemExtent == null ||
          (table.grouping?.groupedColumns.isNotEmpty ?? false) ||
          (table.rowDetails?.expanded.isNotEmpty ?? false));

  @override
  LeafRenderObjectElement createElement() => _MzTimelineLinksElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) {
    final table = context.findAncestorWidgetOfExactType<MzSliverTable>();
    return _RenderMzTimelineLinks(
      controller: _controllerOf(context),
      columnId: columnId,
      links: links,
      style: MzTimelineThemeData.of(context).merge(style),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      labels: MzTimelineLocalizations.of(context),
      semantics: MzTimelineSemantics.maybeOf(context),
      scopeId: MzTimelineSemantics.scopeIdOf(context),
      onLinkTap: onLinkTap,
      rowOf: rowOf,
      rowExtent: rowExtent,
      barOf: _barOf(context),
      vertical: Scrollable.maybeOf(context, axis: Axis.vertical)?.position,
      rowCount: table?.delegate.rowCount,
      dataVersion: table?.delegate.dataVersion,
      hasVariableLayout: _isVariableTable(table),
      itemExtentBuilder: table?.itemExtentBuilder,
      expandedDetails: table?.rowDetails?.expanded,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    // The render object is this library's own.
    // ignore: library_private_types_in_public_api
    _RenderMzTimelineLinks renderObject,
  ) {
    final table = context.findAncestorWidgetOfExactType<MzSliverTable>();
    renderObject
      ..controller = _controllerOf(context)
      ..columnId = columnId
      ..links = links
      ..style = MzTimelineThemeData.of(context).merge(style)
      ..textScaler = MediaQuery.textScalerOf(context)
      ..textDirection = Directionality.of(context)
      ..labels = MzTimelineLocalizations.of(context)
      ..semantics = MzTimelineSemantics.maybeOf(context)
      ..scopeId = MzTimelineSemantics.scopeIdOf(context)
      ..onLinkTap = onLinkTap
      ..rowOf = rowOf
      ..rowExtent = rowExtent
      ..barOf = _barOf(context)
      ..vertical = Scrollable.maybeOf(context, axis: Axis.vertical)?.position
      ..rowCount = table?.delegate.rowCount
      ..dataVersion = table?.delegate.dataVersion
      ..hasVariableLayout = _isVariableTable(table)
      ..itemExtentBuilder = table?.itemExtentBuilder
      ..expandedDetails = table?.rowDetails?.expanded;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(
        DiagnosticsProperty<MzTimelineController>(
          'controller',
          controller,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<Object>(
          'columnId',
          columnId,
          defaultValue: MzTimeline.columnId,
        ),
      )
      ..add(IterableProperty<MzTimelineLink>('links', links))
      ..add(
        DiagnosticsProperty<MzTimelineThemeData>(
          'style',
          style,
          defaultValue: null,
        ),
      )
      ..add(
        ObjectFlagProperty<MzTimelineLinkCallback>.has('onLinkTap', onLinkTap),
      )
      ..add(ObjectFlagProperty<MzTimelineRowOf>.has('rowOf', rowOf))
      ..add(DoubleProperty('rowExtent', rowExtent));
  }
}

/// How many pixels of rows a bucket of lines covers.
const double _kBucket = 512;

/// Lines spanning more buckets than this are kept in a separate list instead.
const int _kMaxBuckets = 8;

/// The most corners of a line, and so the doubles kept per line.
const int _kPoints = 6;
const int _kStride = _kPoints * 2;

/// Hit-test half-widths: 5 px (10 px band) for mouse, 22 px (44 px band)
/// for touch/stylus (WCAG 2.5.8).
const double _kMouseHitTolerance = 5;
const double _kTouchHitTolerance = 22;

/// Dash pattern (px) for conflicting links (non-color indicator, WCAG 1.4.1).
const double _kConflictDash = 6;
const double _kConflictGap = 4;

const Set<PointerDeviceKind> _kTouchKinds = {
  PointerDeviceKind.touch,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
};

typedef _StrokeKey = (int colorValue, double width, bool dashed);

/// Element for [MzTimelineLinks] that attaches a lazy [FocusNode] only when
/// links are interactive (`onLinkTap != null && links.isNotEmpty`), keeping
/// keyboard navigation & activation reachable (WCAG 2.1.1) with zero extra
/// widgets or render objects.
class _MzTimelineLinksElement extends LeafRenderObjectElement {
  _MzTimelineLinksElement(super.widget);

  FocusNode? _focusNode;
  FocusAttachment? _focusAttachment;

  // Whether Escape was pressed here, not in what had the focus before.
  bool _escapeIsDown = false;

  @override
  MzTimelineLinks get widget => super.widget as MzTimelineLinks;

  @override
  _RenderMzTimelineLinks get renderObject =>
      super.renderObject as _RenderMzTimelineLinks;

  bool get _interactive => widget.onLinkTap != null && widget.links.isNotEmpty;

  void _syncFocus() {
    if (_interactive) {
      if (_focusNode == null) {
        final node = FocusNode(debugLabel: 'MzTimelineLinks')
          ..addListener(_onFocusChange);
        _focusNode = node;
        _focusAttachment = node.attach(this, onKeyEvent: _onKeyEvent);
      }
      _focusNode!.canRequestFocus = renderObject.canAcceptKeyboardFocus;
      _focusAttachment!.reparent();
    } else if (_focusNode != null) {
      _focusNode!
        ..removeListener(_onFocusChange)
        ..dispose();
      _focusNode = null;
      _focusAttachment = null;
      renderObject.focusedLinkIndex = -1;
    }
  }

  void _onVisibleLinksChanged({required bool hasVisible}) {
    final node = _focusNode;
    if (node == null) return;
    node.canRequestFocus = _interactive && hasVisible;
  }

  void _requestFocus() {
    final node = _focusNode;
    if (node != null && node.canRequestFocus && !node.hasFocus) {
      node.requestFocus();
    }
  }

  void _announce(String message) => mzTimelineAnnounce(this, message);

  void _onFocusChange() {
    final focused = _focusNode?.hasFocus ?? false;
    _escapeIsDown = false;
    final accepted = renderObject.onKeyboardFocusChanged(hasFocus: focused);
    if (focused && !accepted) {
      _focusNode?.unfocus();
    }
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) return _onEscape(node, event);
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final handled = switch (key) {
      LogicalKeyboardKey.arrowRight ||
      LogicalKeyboardKey.arrowDown => renderObject.moveFocusedLink(1),
      LogicalKeyboardKey.arrowLeft ||
      LogicalKeyboardKey.arrowUp => renderObject.moveFocusedLink(-1),
      LogicalKeyboardKey.enter ||
      LogicalKeyboardKey.numpadEnter ||
      LogicalKeyboardKey.space => renderObject.activateFocusedLink(),
      _ => false,
    };
    return handled ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  // Escape gives the focus back to where it came from, the table as a rule,
  // once the key is up: while it is held, the repeats would go on to the app.
  KeyEventResult _onEscape(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent) _escapeIsDown = true;
    if (!_escapeIsDown) return KeyEventResult.ignored;
    if (event is KeyUpEvent) {
      node.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
    }
    return KeyEventResult.handled;
  }

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    renderObject
      ..onAnnounce = _announce
      ..onVisibleLinksChanged = _onVisibleLinksChanged
      ..onRequestFocus = _requestFocus;
    _syncFocus();
  }

  @override
  void activate() {
    super.activate();
    _focusAttachment?.reparent();
  }

  @override
  void update(covariant MzTimelineLinks newWidget) {
    super.update(newWidget);
    _syncFocus();
  }

  @override
  void unmount() {
    renderObject
      ..onAnnounce = null
      ..onVisibleLinksChanged = null
      ..onRequestFocus = null;
    _focusNode
      ?..removeListener(_onFocusChange)
      ..dispose();
    _focusNode = null;
    _focusAttachment = null;
    super.unmount();
  }
}

class _RenderMzTimelineLinks extends RenderBox
    with MzLazySemanticsMixin
    implements MouseTrackerAnnotation {
  _RenderMzTimelineLinks({
    required this._controller,
    required this._columnId,
    required this._links,
    required this._style,
    required this._textScaler,
    required this._textDirection,
    required this._labels,
    required this._semantics,
    required this._scopeId,
    required this._onLinkTap,
    required this._rowOf,
    required this._rowExtent,
    required this._barOf,
    required this._vertical,
    required this._rowCount,
    required this._dataVersion,
    required this._hasVariableLayout,
    required this._itemExtentBuilder,
    required Set<Object>? expandedDetails,
  }) : _expandedDetails = expandedDetails == null
           ? null
           : Set<Object>.of(expandedDetails) {
    _tap = TapGestureRecognizer()..onTapUp = _tapUp;
  }

  late final TapGestureRecognizer _tap;
  Listenable? _listening;

  MzTimelineController get controller => _controller;
  MzTimelineController _controller;
  set controller(MzTimelineController value) {
    if (identical(value, _controller)) return;
    _controller = value;
    _cachedEdits = null;
    _routeGen++;
    _relisten();
  }

  Object get columnId => _columnId;
  Object _columnId;
  set columnId(Object value) {
    if (value == _columnId) return;
    _columnId = value;
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  List<MzTimelineLink> get links => _links;
  List<MzTimelineLink> _links;
  set links(List<MzTimelineLink> value) {
    if (identical(value, _links)) return;
    if (value.isEmpty) {
      final hadState = _links.isNotEmpty || _indexed || _byKeyNotEmpty;
      _links = value;
      if (hadState) {
        _releaseBuffers();
        markNeedsPaint();
        if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
      }
      return;
    }
    // An equal list (built anew in a build) keeps the lines as they are.
    final same = listEquals(value, _links);
    _links = value;
    if (same) return;
    _hovered = null;
    _hitMouse = false;
    _focusedLinkIndex = -1;
    _indexed = false;
    _shownCount = 0;
    markNeedsPaint();
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  bool get _byKeyNotEmpty =>
      _keyToId.isNotEmpty ||
      _points.isNotEmpty ||
      _buckets.isNotEmpty ||
      _long.isNotEmpty;

  MzTimelineThemeData get style => _style;
  MzTimelineThemeData _style;
  set style(MzTimelineThemeData value) {
    if (value == _style) return;
    if (value.barHeight != _style.barHeight) _routeGen++;
    _style = value;
    markNeedsPaint();
  }

  TextScaler get textScaler => _textScaler;
  TextScaler _textScaler;
  set textScaler(TextScaler value) {
    if (value == _textScaler) return;
    _textScaler = value;
    _routeGen++;
    markNeedsPaint();
  }

  TextDirection get textDirection => _textDirection;
  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  MzTimelineLocalizations get labels => _labels;
  MzTimelineLocalizations _labels;
  set labels(MzTimelineLocalizations value) {
    if (identical(value, _labels)) return;
    _labels = value;
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  MzTimelineSemanticsResolver? get semantics => _semantics;
  MzTimelineSemanticsResolver? _semantics;
  set semantics(MzTimelineSemanticsResolver? value) {
    if (value == _semantics) return;
    _semantics = value;
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  String? get scopeId => _scopeId;
  String? _scopeId;
  set scopeId(String? value) {
    if (value == _scopeId) return;
    _scopeId = value;
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  MzTimelineLinkCallback? get onLinkTap => _onLinkTap;
  MzTimelineLinkCallback? _onLinkTap;
  set onLinkTap(MzTimelineLinkCallback? value) {
    final had = _onLinkTap != null;
    final has = value != null;
    _onLinkTap = value;
    if (had != has && owner?.semanticsOwner != null) {
      markNeedsSemanticsUpdate();
    }
  }

  MzTimelineRowOf? get rowOf => _rowOf;
  MzTimelineRowOf? _rowOf;
  set rowOf(MzTimelineRowOf? value) {
    _rowOf = value;
    _reread = true;
    markNeedsPaint();
  }

  /// Whether the next paint lazily re-checks visible rows' bars (and
  /// rebuilds buckets if structure may have changed).
  bool _reread = true;

  double get rowExtent => _rowExtent;
  double _rowExtent;
  set rowExtent(double value) {
    if (value == _rowExtent) return;
    _rowExtent = value;
    _rowGeomDirty = true;
    _routeGen++;
    _bucketsDirty = true;
    markNeedsPaint();
  }

  Object? Function(int row)? get barOf => _barOf;
  Object? Function(int row)? _barOf;
  set barOf(Object? Function(int row)? value) {
    if (!identical(_barOf, value)) _cachedEdits = null;
    _barOf = value;
    _reread = true;
    markNeedsPaint();
  }

  ScrollPosition? get vertical => _vertical;
  ScrollPosition? _vertical;
  set vertical(ScrollPosition? value) {
    if (identical(value, _vertical)) return;
    _vertical = value;
    _relisten();
  }

  int? get rowCount => _rowCount;
  int? _rowCount;
  set rowCount(int? value) {
    if (value == _rowCount) return;
    _rowCount = value;
    _rowGeomDirty = true;
    _bucketsDirty = true;
    _reread = true;
    markNeedsPaint();
  }

  Object? get dataVersion => _dataVersion;
  Object? _dataVersion;
  set dataVersion(Object? value) {
    if (value == _dataVersion) return;
    _dataVersion = value;
    _rowGeomDirty = true;
    _bucketsDirty = true;
    _reread = true;
    markNeedsPaint();
  }

  bool get hasVariableLayout => _hasVariableLayout;
  bool _hasVariableLayout;
  set hasVariableLayout(bool value) {
    if (value == _hasVariableLayout) return;
    _hasVariableLayout = value;
    _rowGeomDirty = true;
    if (!value && _measuredRows.isNotEmpty) {
      _measuredRows.clear();
      _measuredScratch.clear();
      _lastMinDrift = 0;
      _lastMaxDrift = 0;
      _minMeasuredRow = -1;
      _maxMeasuredRow = -1;
      _routeGen++;
      _bucketsDirty = true;
      markNeedsPaint();
    } else if (value) {
      markNeedsPaint();
    }
  }

  MzTableItemExtentBuilder? get itemExtentBuilder => _itemExtentBuilder;
  MzTableItemExtentBuilder? _itemExtentBuilder;
  set itemExtentBuilder(MzTableItemExtentBuilder? value) {
    if (identical(value, _itemExtentBuilder)) return;
    _itemExtentBuilder = value;
    if (_hasVariableLayout) {
      _rowGeomDirty = true;
      _routeGen++;
      _bucketsDirty = true;
      markNeedsPaint();
    }
  }

  Set<Object>? _expandedDetails;
  Set<Object>? get expandedDetails => _expandedDetails;
  set expandedDetails(Set<Object>? value) {
    if (setEquals(value, _expandedDetails)) return;
    _expandedDetails = value == null ? null : Set<Object>.of(value);
    if (_hasVariableLayout) {
      _rowGeomDirty = true;
      markNeedsPaint();
    }
  }

  void Function(String)? onAnnounce;
  void Function({required bool hasVisible})? onVisibleLinksChanged;
  VoidCallback? onRequestFocus;

  bool? _lastHasVisibleLinks;
  bool get canAcceptKeyboardFocus =>
      _onLinkTap != null &&
      _links.isNotEmpty &&
      (_shownCount > 0 || !_hasPaintedOnce);
  bool _hasPaintedOnce = false;

  void _syncVisibleFocusAvailability() {
    _hasPaintedOnce = true;
    final hasVisible = _shownCount > 0;
    if (hasVisible != _lastHasVisibleLinks) {
      _lastHasVisibleLinks = hasVisible;
      onVisibleLinksChanged?.call(hasVisible: hasVisible);
    }
  }

  MzTimelineLink? _hovered;
  bool _hitMouse = false;
  bool _tapTouch = false;
  int get focusedLinkIndex => _focusedLinkIndex;
  int _focusedLinkIndex = -1;
  Map<int, SemanticsNode> _linkNodes = {};

  set focusedLinkIndex(int value) {
    if (value == _focusedLinkIndex) return;
    _focusedLinkIndex = value;
    markNeedsPaint();
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  String _labelForLink(int i) {
    final link = _links[i];
    final fromK = _linkFromKey[i];
    final toK = _linkToKey[i];
    final fromLabel = switch (_endLabels[fromK]) {
      final s? when s.isNotEmpty => s,
      _ => '${link.from}',
    };
    final toLabel = switch (_endLabels[toK]) {
      final s? when s.isNotEmpty => s,
      _ => '${link.to}',
    };
    return _labels.linkSemantics(
      from: fromLabel,
      to: toLabel,
      type: link.type,
      critical: link.critical,
      conflict: _conflict[i] != 0,
    );
  }

  bool onKeyboardFocusChanged({required bool hasFocus}) {
    if (!hasFocus) {
      focusedLinkIndex = -1;
      return false;
    }
    if (_shownCount == 0 && _links.isNotEmpty) _populateShownForQuery();
    if (_shownCount == 0) {
      focusedLinkIndex = -1;
      return false;
    }
    var alreadyShown = false;
    for (var k = 0; k < _shownCount; k++) {
      if (_shown[k] == _focusedLinkIndex) {
        alreadyShown = true;
        break;
      }
    }
    if (!alreadyShown) {
      focusedLinkIndex = _shown[0];
    }
    onAnnounce?.call(_labelForLink(_focusedLinkIndex));
    return true;
  }

  bool moveFocusedLink(int delta) {
    if (_shownCount == 0 && _links.isNotEmpty) _populateShownForQuery();
    if (_shownCount == 0) return false;
    var pos = -1;
    for (var k = 0; k < _shownCount; k++) {
      if (_shown[k] == _focusedLinkIndex) {
        pos = k;
        break;
      }
    }
    final next = pos < 0
        ? (delta >= 0 ? 0 : _shownCount - 1)
        : (pos + delta) % _shownCount;
    final target = _shown[next < 0 ? next + _shownCount : next];
    focusedLinkIndex = target;
    onAnnounce?.call(_labelForLink(target));
    return true;
  }

  bool activateFocusedLink() {
    final cb = _onLinkTap;
    if (cb == null ||
        _focusedLinkIndex < 0 ||
        _focusedLinkIndex >= _links.length) {
      return false;
    }
    if (!_indexed || _reread) _populateShownForQuery();
    final i = _focusedLinkIndex;
    if (i >= _links.length || !_place()) return false;
    _ensureRouted(i);
    if (_count[i] == 0) return false;
    final clip = _bodyClip();
    if (clip.isEmpty) return false;
    final b = i * 4;
    final rect = Rect.fromLTRB(
      _bounds[b] + _dx,
      _bounds[b + 1] + _dy,
      _bounds[b + 2] + _dx,
      _bounds[b + 3] + _dy,
    ).inflate(4).intersect(clip);
    if (rect.isEmpty) return false;
    cb(_links[i], localToGlobal(rect.center));
    return true;
  }

  // Cached MzTimelineEdits so hitTestSelf avoids allocating on pointer hits.
  MzTimelineEdits? _cachedEdits;
  MzTimelineEditing? _cachedEditing;
  Object? Function(int row)? _cachedEditsBarOf;

  void _onVisualChange() {
    markNeedsPaint();
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  void _onHighlightModeChanged(FocusHighlightMode mode) {
    if (_focusedLinkIndex >= 0) markNeedsPaint();
  }

  void _relisten() {
    if (!attached) return;
    _listening?.removeListener(_onVisualChange);
    _listening = Listenable.merge([
      _controller.headerRepaint,
      ?_vertical,
      _controller.barDraft,
      _controller.linkDraft,
    ])..addListener(_onVisualChange);
    _onVisualChange();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    FocusManager.instance.addHighlightModeListener(_onHighlightModeChanged);
    _relisten();
  }

  @override
  void detach() {
    FocusManager.instance.removeHighlightModeListener(_onHighlightModeChanged);
    _listening?.removeListener(_onVisualChange);
    _listening = null;
    _cachedEdits = null;
    _lastHasVisibleLinks = null;
    _hasPaintedOnce = false;
    super.detach();
  }

  @override
  void dispose() {
    _tap.dispose();
    _releaseBuffers();
    super.dispose();
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<MzTimelineController>('controller', controller))
      ..add(IntProperty('links', _links.length))
      ..add(DiagnosticsProperty<MzTimelineLink>('hovered', _hovered))
      ..add(DoubleProperty('rowExtent', _rowExtent))
      ..add(IntProperty('routes', _routes));
  }

  /// How many times a line was routed, from the first paint on.
  int _routes = 0;

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    if (_hasVariableLayout) _rowGeomDirty = true;
  }

  // ---------------------------------------------------------------------
  // Line geometry (lazy O(visible) routing + zoom-independent buckets)
  // ---------------------------------------------------------------------

  bool _indexed = false;
  bool _bucketsDirty = false;
  int _routeGen = 1;
  int _dataGen = 1;

  double _routedDayExtent = 0;
  int _routedStartDay = 0;
  Object? _bucketsDataVersion;
  int? _bucketsRowCount;
  double _bucketsRowExtent = 0;
  int _bucketsLead = 0;

  /// The key of the bar whose drag preview the lines last showed.
  Object? _drafted;

  // Dense key table: key <-> dense keyId in 0.._keys.length - 1.
  final Map<Object, int> _keyToId = {};
  final List<Object> _keys = [];
  final List<List<int>> _linksOfKey = [];

  // Per-key flat typed storage (zero Map lookups on hot routing/zoom paths).
  Int32List _endRow = Int32List(0);
  Int32List _endStartDay = Int32List(0);
  Int32List _endEndDay = Int32List(0);
  Int32List _endRowStartDay = Int32List(0);
  Int32List _endRowEndDay = Int32List(0);
  Uint8List _endHasRowDates = Uint8List(0);
  Uint8List _endMilestone = Uint8List(0);
  Uint8List _endValid = Uint8List(0);
  Int32List _rowReadGen = Int32List(0);
  Int32List _endDataGen = Int32List(0);
  Int32List _endRouteGen = Int32List(0);
  Float64List _endBounds = Float64List(0);
  List<String?> _endLabels = const [];

  // Per-link flat typed storage.
  Int32List _linkFromKey = Int32List(0);
  Int32List _linkToKey = Int32List(0);
  Int32List _linkRouteGen = Int32List(0);
  Int32List _linkDataGen = Int32List(0);
  Float64List _points = Float64List(0);
  Uint8List _count = Uint8List(0);
  Uint8List _conflict = Uint8List(0);
  Float64List _bounds = Float64List(0);
  // Distinct Int32List sentinels that cannot collide with valid negative
  // bucket indices (e.g. estimated rows above the viewport when actual row
  // heights are smaller than rowExtent).
  static const int _kUnfiled = -0x3fffffff;
  static const int _kLong = -0x3ffffffe;
  static const int _kMinBucket = _kLong + 1;
  static const int _kMaxBucket = 0x3fffffff;

  Int32List _bucketFrom = Int32List(0);
  Int32List _bucketTo = Int32List(0);
  final Map<int, List<int>> _buckets = {};
  final Set<int> _long = {};

  // Bounded current-frame snapshot of mounted visible rows for variable-height
  // tables (row -> top, h). Pruned on every sync so it stays O(visible).
  Map<int, (double top, double height)> _measuredRows = {};
  Map<int, (double top, double height)> _measuredScratch = {};
  bool _rowGeomDirty = true;
  double _lastSyncDy = double.nan;
  int _lastSyncLead = -1;
  double _lastMinDrift = 0;
  double _lastMaxDrift = 0;
  int _minMeasuredRow = -1;
  int _maxMeasuredRow = -1;
  double _minMeasuredTop = 0;
  double _maxMeasuredBottom = 0;

  // Lines painted last, in ascending link order, for hit tests & semantics.
  Int32List _shown = Int32List(0);
  int _shownCount = 0;
  Int32List _stamp = Int32List(0);
  int _paintId = 0;
  double _dx = 0;
  double _dy = 0;

  // Leading pinned rows.
  int _lead = 0;
  double _pinnedShift = 0;
  bool _pinnedShiftChanged = false;
  final Set<int> _pinnedKeys = {};

  // Viewport bounds in content coordinates during paint.
  double _seenLeft = 0;
  double _seenTop = 0;
  double _seenRight = 0;
  double _seenBottom = 0;

  // Reusable paints & batched paths (cleared when links become empty).
  final Paint _stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round;
  final Paint _fill = Paint();
  final Map<_StrokeKey, Path> _strokeBatches = {};
  final Map<int, Path> _headBatches = {};
  final List<Path> _pathPool = [];
  int _poolUsed = 0;

  Path _acquirePath() {
    if (_poolUsed < _pathPool.length) {
      return _pathPool[_poolUsed++]..reset();
    }
    final path = Path();
    _pathPool.add(path);
    _poolUsed++;
    return path;
  }

  void _releaseBuffers() {
    _indexed = false;
    _bucketsDirty = false;
    _shownCount = 0;
    _hovered = null;
    _hitMouse = false;
    _focusedLinkIndex = -1;
    _linkNodes = {};
    _drafted = null;
    _keyToId.clear();
    _keys.clear();
    _linksOfKey.clear();
    _pinnedKeys.clear();
    _buckets.clear();
    _long.clear();
    _measuredRows.clear();
    _measuredScratch.clear();
    _rowGeomDirty = true;
    _lastSyncDy = double.nan;
    _lastSyncLead = -1;
    _lastMinDrift = 0;
    _lastMaxDrift = 0;
    _minMeasuredRow = -1;
    _maxMeasuredRow = -1;
    _endRow = Int32List(0);
    _endStartDay = Int32List(0);
    _endEndDay = Int32List(0);
    _endRowStartDay = Int32List(0);
    _endRowEndDay = Int32List(0);
    _endHasRowDates = Uint8List(0);
    _endMilestone = Uint8List(0);
    _endValid = Uint8List(0);
    _rowReadGen = Int32List(0);
    _endDataGen = Int32List(0);
    _endRouteGen = Int32List(0);
    _endBounds = Float64List(0);
    _endLabels = const [];
    _linkFromKey = Int32List(0);
    _linkToKey = Int32List(0);
    _linkRouteGen = Int32List(0);
    _linkDataGen = Int32List(0);
    _points = Float64List(0);
    _count = Uint8List(0);
    _conflict = Uint8List(0);
    _bounds = Float64List(0);
    _bucketFrom = Int32List(0);
    _bucketTo = Int32List(0);
    _stamp = Int32List(0);
    _shown = Int32List(0);
    _strokeBatches.clear();
    _headBatches.clear();
    _pathPool.clear();
    _poolUsed = 0;
    _cachedEdits = null;
    _cachedEditing = null;
    _cachedEditsBarOf = null;
  }

  int _internKey(Object key) {
    final existing = _keyToId[key];
    if (existing != null) return existing;
    final id = _keys.length;
    _keyToId[key] = id;
    _keys.add(key);
    _linksOfKey.add([]);
    return id;
  }

  void _index() {
    _indexed = true;
    _bucketsDirty = false;
    _reread = false;
    _keyToId.clear();
    _keys.clear();
    _linksOfKey.clear();
    _pinnedKeys.clear();
    _buckets.clear();
    _long.clear();
    _routeGen++;
    _dataGen++;
    final n = _links.length;
    _linkFromKey = Int32List(n);
    _linkToKey = Int32List(n);
    for (var i = 0; i < n; i++) {
      final link = _links[i];
      final f = _internKey(link.from);
      final t = _internKey(link.to);
      _linkFromKey[i] = f;
      _linkToKey[i] = t;
      _linksOfKey[f].add(i);
      if (t != f) _linksOfKey[t].add(i);
    }
    final kCount = _keys.length;
    _endRow = Int32List(kCount)..fillRange(0, kCount, -1);
    _endStartDay = Int32List(kCount);
    _endEndDay = Int32List(kCount);
    _endRowStartDay = Int32List(kCount);
    _endRowEndDay = Int32List(kCount);
    _endHasRowDates = Uint8List(kCount);
    _endMilestone = Uint8List(kCount);
    _endValid = Uint8List(kCount);
    _rowReadGen = Int32List(kCount);
    _endDataGen = Int32List(kCount);
    _endRouteGen = Int32List(kCount);
    _endBounds = Float64List(kCount * 4);
    _endLabels = List<String?>.filled(kCount, null);

    _linkRouteGen = Int32List(n);
    _linkDataGen = Int32List(n);
    _points = Float64List(n * _kStride);
    _count = Uint8List(n);
    _conflict = Uint8List(n);
    _bounds = Float64List(n * 4);
    _bucketFrom = Int32List(n)..fillRange(0, n, _kUnfiled);
    _bucketTo = Int32List(n)..fillRange(0, n, _kUnfiled);
    _stamp = Int32List(n);
    if (_shown.isEmpty) _shown = Int32List(64);
    _routedDayExtent = _controller.dayExtent;
    _routedStartDay = _controller.startDay;
    _rebuildBuckets(readRows: true);
  }

  /// Resolves only the row index (and fallback dates from [rowOf]) for
  /// key [k] without calling [barOf] or routing off-screen links.
  void _readKeyRow(int k) {
    if (_rowReadGen[k] == _dataGen) return;
    _rowReadGen[k] = _dataGen;
    final key = _keys[k];
    int index;
    if (_rowOf case final rowOf?) {
      final row = rowOf(key);
      if (row == null) {
        _endRow[k] = -1;
        _endHasRowDates[k] = 0;
        return;
      }
      index = row.index;
      final startDay = mzDayOf(row.start);
      final endDay = mzDayOf(row.end);
      _endRowStartDay[k] = startDay;
      _endRowEndDay[k] = endDay < startDay ? startDay : endDay;
      _endHasRowDates[k] = 1;
    } else if (key is int) {
      index = key;
      _endHasRowDates[k] = 0;
    } else {
      _endRow[k] = -1;
      _endHasRowDates[k] = 0;
      return;
    }
    if (index < 0 || (_rowCount != null && index >= _rowCount!)) {
      _endRow[k] = -1;
      return;
    }
    _endRow[k] = index;
  }

  /// Rebuilds vertical buckets in O(links) without calling [barOf] or
  /// routing any link.
  void _rebuildBuckets({required bool readRows}) {
    _bucketsDirty = false;
    _buckets.clear();
    _long.clear();
    _pinnedKeys.clear();
    final kCount = _keys.length;
    for (var k = 0; k < kCount; k++) {
      if (readRows) _readKeyRow(k);
      final row = _endRow[k];
      if (row >= 0 && row < _lead) _pinnedKeys.add(k);
    }
    final n = _links.length;
    for (var i = 0; i < n; i++) {
      _bucketFrom[i] = _kUnfiled;
      _bucketTo[i] = _kUnfiled;
      final rowA = _endRow[_linkFromKey[i]];
      final rowB = _endRow[_linkToKey[i]];
      if (rowA < 0 || rowB < 0) continue;
      final (topA, botA) = _verticalSpanOf(rowA);
      final (topB, botB) = _verticalSpanOf(rowB);
      final top = math.min(topA, topB);
      final bot = math.max(botA, botB) + 8;
      _fileFresh(
        i,
        (top / _kBucket).floor().clamp(_kMinBucket, _kMaxBucket),
        (bot / _kBucket).floor().clamp(_kMinBucket, _kMaxBucket),
      );
    }
    _bucketsDataVersion = _dataVersion;
    _bucketsRowCount = _rowCount;
    _bucketsRowExtent = _rowExtent;
    _bucketsLead = _lead;
  }

  void _fileFresh(int i, int first, int last) {
    final (from, to) = last < first
        ? (_kUnfiled, _kUnfiled)
        : last - first > _kMaxBuckets
        ? (_kLong, _kLong)
        : (first, last);
    _bucketFrom[i] = from;
    _bucketTo[i] = to;
    if (from == _kLong) {
      _long.add(i);
    } else if (from != _kUnfiled) {
      for (var k = from; k <= to; k++) {
        (_buckets[k] ??= []).add(i);
      }
    }
  }

  static void _swapRemove(List<int> list, int value) {
    final idx = list.indexOf(value);
    if (idx < 0) return;
    final last = list.removeLast();
    if (idx < list.length) list[idx] = last;
  }

  /// Updates the bucket membership of one link [i] with O(1) swap-remove
  /// and empty bucket cleanup.
  void _file(int i, int first, int last) {
    final clampedFirst = first.clamp(_kMinBucket, _kMaxBucket);
    final clampedLast = last.clamp(_kMinBucket, _kMaxBucket);
    final (from, to) = clampedLast < clampedFirst
        ? (_kUnfiled, _kUnfiled)
        : clampedLast - clampedFirst > _kMaxBuckets
        ? (_kLong, _kLong)
        : (clampedFirst, clampedLast);
    if (_bucketFrom[i] == from && _bucketTo[i] == to) return;
    final oldFrom = _bucketFrom[i];
    if (oldFrom == _kLong) {
      _long.remove(i);
    } else if (oldFrom != _kUnfiled) {
      for (var k = oldFrom; k <= _bucketTo[i]; k++) {
        final bucket = _buckets[k];
        if (bucket != null) {
          _swapRemove(bucket, i);
          if (bucket.isEmpty) _buckets.remove(k);
        }
      }
    }
    _bucketFrom[i] = from;
    _bucketTo[i] = to;
    if (from == _kLong) {
      _long.add(i);
    } else if (from != _kUnfiled) {
      for (var k = from; k <= to; k++) {
        (_buckets[k] ??= []).add(i);
      }
    }
  }

  /// Syncs a bounded current-frame snapshot of mounted visible timeline cells
  /// when the enclosing table has variable heights, active groups, or expanded
  /// row details. Skips the subtree walk when vertical scroll and layout have
  /// not changed (e.g. hover, zoom, sideways scroll, or drag preview).
  void _syncRowGeometry() {
    if (!_hasVariableLayout) return;
    if (!_rowGeomDirty &&
        _dy == _lastSyncDy &&
        _lead == _lastSyncLead &&
        !_pinnedShiftChanged) {
      return;
    }
    _rowGeomDirty = false;
    _lastSyncDy = _dy;
    _lastSyncLead = _lead;

    final table = MzTableForeground.maybeOf(this);
    if (table is! RenderMzTableNode) return;
    final selfInTable = MatrixUtils.transformPoint(
      getTransformTo(table),
      Offset.zero,
    ).dy;

    final next = _measuredScratch..clear();
    var minRow = -1;
    var maxRow = -1;
    var minTop = 0.0;
    var maxBot = 0.0;
    var rowChanged = false;

    void visit(RenderObject child) {
      if (identical(child, this) || child is RenderMzTableNode) return;
      if (child is RenderMzTimelineRowCell) {
        if (!child.attached ||
            !child.hasSize ||
            !identical(child.controller, _controller)) {
          return;
        }
        final row = child.cell.row;
        final cellInTable = MatrixUtils.transformPoint(
          child.getTransformTo(table),
          Offset.zero,
        ).dy;
        final top = cellInTable - selfInTable - _dy;
        final h = child.size.height;
        next[row] = (top, h);
        final prev = _measuredRows[row];
        if (prev != null) {
          if ((prev.$1 - top).abs() > 0.01 || (prev.$2 - h).abs() > 0.01) {
            rowChanged = true;
          }
        } else {
          final expectedTop = row < _lead
              ? row * _rowExtent + _pinnedShift
              : row * _rowExtent +
                    (row <= _minMeasuredRow ? _lastMinDrift : _lastMaxDrift);
          if ((top - expectedTop).abs() > 0.5 ||
              (h - _rowExtent).abs() > 0.01) {
            rowChanged = true;
          }
        }
        if (row >= _lead) {
          if (minRow < 0 || row < minRow) {
            minRow = row;
            minTop = top;
          }
          if (row > maxRow) {
            maxRow = row;
            maxBot = top + h;
          }
        }
        return;
      }
      mzVisitPainted(child, visit);
    }

    mzVisitPainted(table, visit);
    final hadRows = _measuredRows.isNotEmpty;
    // Swap maps so _measuredRows holds ONLY currently mounted rows.
    _measuredScratch = _measuredRows;
    _measuredRows = next;
    _measuredScratch.clear();

    if (_measuredRows.isEmpty) {
      _minMeasuredRow = -1;
      _maxMeasuredRow = -1;
      _lastMinDrift = 0;
      _lastMaxDrift = 0;
      if (hadRows) {
        _routeGen++;
        _bucketsDirty = true;
      }
      return;
    }

    _minMeasuredRow = minRow;
    _maxMeasuredRow = maxRow;
    _minMeasuredTop = minTop;
    _maxMeasuredBottom = maxBot;
    final newMinDrift = minRow >= 0 ? minTop - minRow * _rowExtent : 0.0;
    final newMaxDrift = maxRow >= 0 ? maxBot - (maxRow + 1) * _rowExtent : 0.0;
    final driftChanged =
        (newMinDrift - _lastMinDrift).abs() > 0.5 ||
        (newMaxDrift - _lastMaxDrift).abs() > 0.5;
    _lastMinDrift = newMinDrift;
    _lastMaxDrift = newMaxDrift;
    if (rowChanged || driftChanged) {
      _routeGen++;
      if (driftChanged || !hadRows) _bucketsDirty = true;
    }
  }

  /// Vertical `(top, bottom)` of row [row] in content coordinates.
  (double top, double bottom) _verticalSpanOf(int row) {
    if (_hasVariableLayout) {
      if (_measuredRows[row] case (final top, final h)) {
        return (top, top + h);
      }
      final h = _itemExtentBuilder?.call(row) ?? _rowExtent;
      if (row < _lead) {
        final top = row * _rowExtent + _pinnedShift;
        return (top, top + h);
      }
      if (_minMeasuredRow >= 0) {
        if (row < _minMeasuredRow) {
          final top = _minMeasuredTop - (_minMeasuredRow - row) * _rowExtent;
          return (top, top + h);
        }
        if (row > _maxMeasuredRow) {
          final top =
              _maxMeasuredBottom + (row - _maxMeasuredRow - 1) * _rowExtent;
          return (top, top + h);
        }
      }
      final top = row * _rowExtent;
      return (top, top + h);
    }
    final top = row * _rowExtent + (row < _lead ? _pinnedShift : 0);
    return (top, top + _rowExtent);
  }

  /// Row index at content coordinate [contentY], or -1 if out of bounds.
  int _rowAtContentY(double contentY) {
    if (_hasVariableLayout && _measuredRows.isNotEmpty) {
      for (final MapEntry(key: row, value: (top, h)) in _measuredRows.entries) {
        if (contentY >= top && contentY < top + h) {
          return _rowCount != null && row >= _rowCount! ? -1 : row;
        }
      }
    }
    final row = (contentY / _rowExtent).floor();
    if (row < 0 || (_rowCount != null && row >= _rowCount!)) return -1;
    return row;
  }

  /// Sets the offset from content to local coordinates; returns false when
  /// the timeline column is not visible in the scrolling body (hidden,
  /// pinned, or not yet laid out).
  bool _place() {
    final lead = _lead;
    final shift = _pinnedShift;
    if (MzTableForeground.maybeOf(this) case final table?) {
      _lead = table.leadingRows;
      _dy = table.rowY(_lead, 0);
      _pinnedShift = table.rowY(0, 0) - _dy;
    } else {
      final vertical = _vertical;
      _dy = vertical != null && vertical.hasPixels ? -vertical.pixels : 0;
      _lead = 0;
      _pinnedShift = 0;
    }
    _pinnedShiftChanged = _pinnedShift != shift;
    if (_lead != lead && _links.isNotEmpty) {
      _routeGen++;
      _bucketsDirty = true;
    }
    final visible = _controller.visibleExtent;
    if (visible == null) {
      _dx = 0;
      return false;
    }
    _dx = _controller.bodyStart - visible.start;
    return true;
  }

  void _invalidateKeyForDraft(Object key) {
    final k = _keyToId[key];
    if (k == null) return;
    _endRouteGen[k] = 0;
    for (final i in _linksOfKey[k]) {
      _linkRouteGen[i] = 0;
    }
  }

  void _prepareForPaint() {
    if (_hasVariableLayout) _syncRowGeometry();
    if (!_indexed) {
      _index();
    } else {
      if (_controller.dayExtent != _routedDayExtent ||
          _controller.startDay != _routedStartDay) {
        _routedDayExtent = _controller.dayExtent;
        _routedStartDay = _controller.startDay;
        _routeGen++;
      }
      if (_rowExtent != _bucketsRowExtent || _lead != _bucketsLead) {
        _routeGen++;
        _bucketsDirty = true;
      }
      if (_reread) {
        _reread = false;
        _dataGen++;
        final structureChanged =
            _rowCount != _bucketsRowCount ||
            (_dataVersion != null
                ? _dataVersion != _bucketsDataVersion
                : _rowOf != null);
        if (structureChanged) _bucketsDirty = true;
      }
      if (_bucketsDirty) {
        _rebuildBuckets(
          readRows:
              _dataVersion == null ||
              _dataVersion != _bucketsDataVersion ||
              _rowCount != _bucketsRowCount,
        );
      }
      if (_pinnedShiftChanged && _pinnedKeys.isNotEmpty) {
        for (final k in _pinnedKeys) {
          _endRouteGen[k] = 0;
          for (final i in _linksOfKey[k]) {
            _linkRouteGen[i] = 0;
            final rowA = _endRow[_linkFromKey[i]];
            final rowB = _endRow[_linkToKey[i]];
            if (rowA < 0 || rowB < 0) continue;
            final (topA, botA) = _verticalSpanOf(rowA);
            final (topB, botB) = _verticalSpanOf(rowB);
            final top = math.min(topA, topB);
            final bot = math.max(botA, botB) + 8;
            _file(i, (top / _kBucket).floor(), (bot / _kBucket).floor());
          }
        }
      }
    }
    final drafted = _controller.barDraft.value?.key;
    if (drafted != _drafted) {
      if (_drafted case final old?) _invalidateKeyForDraft(old);
      _drafted = drafted;
    }
    if (drafted != null) _invalidateKeyForDraft(drafted);
  }

  /// Refreshes key [k]'s row & bar data for the current [_dataGen].
  /// Returns `true` if its bar geometry changed (and invalidates incident
  /// links so they re-route).
  bool _refreshKeyData(int k) {
    if (_endDataGen[k] == _dataGen) {
      if (_endRouteGen[k] != _routeGen) _ensureKeyGeometry(k);
      return false;
    }
    final oldRow = _endRow[k];
    _readKeyRow(k);
    final row = _endRow[k];
    _endDataGen[k] = _dataGen;
    _endRouteGen[k] = _routeGen;
    final prevValid = _endValid[k] != 0;
    final b = k * 4;
    final prevL = _endBounds[b];
    final prevT = _endBounds[b + 1];
    final prevR = _endBounds[b + 2];
    final prevB = _endBounds[b + 3];

    if (row < 0) {
      _endValid[k] = 0;
      _endLabels[k] = null;
      if (oldRow >= 0 && oldRow < _lead) _pinnedKeys.remove(k);
      if (prevValid) {
        for (final i in _linksOfKey[k]) {
          _linkRouteGen[i] = 0;
        }
        return true;
      }
      return false;
    }

    if (row < _lead) {
      _pinnedKeys.add(k);
    } else if (oldRow >= 0 && oldRow < _lead) {
      _pinnedKeys.remove(k);
    }

    final key = _keys[k];
    final bar = _barAt(row, key, k);
    if (bar == null) {
      _endValid[k] = 0;
      _endLabels[k] = null;
      if (prevValid) {
        for (final i in _linksOfKey[k]) {
          _linkRouteGen[i] = 0;
        }
        return true;
      }
      return false;
    }

    final startDay = mzDayOf(bar.start);
    final endDay = mzDayOf(bar.end);
    _endStartDay[k] = startDay;
    _endEndDay[k] = endDay;
    _endMilestone[k] = bar.milestone ? 1 : 0;
    _endLabels[k] = bar.label;

    final draft = _controller.barDraft.value;
    final useDraft = draft != null && draft.key == key;
    final rect = _barRectFromDays(
      useDraft ? draft.start : startDay,
      useDraft ? draft.end : endDay,
      bar.milestone,
      _cellRect(row),
    );
    _endValid[k] = 1;
    _endBounds
      ..[b] = rect.left
      ..[b + 1] = rect.top
      ..[b + 2] = rect.right
      ..[b + 3] = rect.bottom;

    final moved = !prevValid || !_sameBounds(prevL, prevT, prevR, prevB, rect);
    if (moved) {
      for (final i in _linksOfKey[k]) {
        _linkRouteGen[i] = 0;
      }
    }
    if (row != oldRow) {
      for (final i in _linksOfKey[k]) {
        final rowA = _endRow[_linkFromKey[i]];
        final rowB = _endRow[_linkToKey[i]];
        if (rowA < 0 || rowB < 0) continue;
        final (topA, botA) = _verticalSpanOf(rowA);
        final (topB, botB) = _verticalSpanOf(rowB);
        _file(
          i,
          (math.min(topA, topB) / _kBucket).floor(),
          ((math.max(botA, botB) + 8) / _kBucket).floor(),
        );
      }
    }
    return moved;
  }

  /// Recomputes key [k]'s bar rect from cached day coordinates on zoom /
  /// drag without calling [rowOf] or [barOf].
  void _ensureKeyGeometry(int k) {
    if (_endDataGen[k] != _dataGen) {
      _refreshKeyData(k);
      return;
    }
    if (_endRouteGen[k] == _routeGen) return;
    _endRouteGen[k] = _routeGen;
    if (_endValid[k] == 0) return;
    final row = _endRow[k];
    if (row < 0) {
      _endValid[k] = 0;
      return;
    }
    final draft = _controller.barDraft.value;
    final useDraft = draft != null && draft.key == _keys[k];
    final rect = _barRectFromDays(
      useDraft ? draft.start : _endStartDay[k],
      useDraft ? draft.end : _endEndDay[k],
      _endMilestone[k] != 0,
      _cellRect(row),
    );
    final b = k * 4;
    _endBounds
      ..[b] = rect.left
      ..[b + 1] = rect.top
      ..[b + 2] = rect.right
      ..[b + 3] = rect.bottom;
  }

  static bool _sameBounds(double l, double t, double r, double b, Rect rect) {
    const e = 0.01;
    return (l - rect.left).abs() < e &&
        (t - rect.top).abs() < e &&
        (r - rect.right).abs() < e &&
        (b - rect.bottom).abs() < e;
  }

  MzTimelineBar? _barAt(int row, Object? key, int? keyId) {
    if (row < 0 || (_rowCount != null && row >= _rowCount!)) return null;
    final barOf = _barOf;
    final bar = barOf == null
        ? (keyId != null && _endHasRowDates[keyId] != 0
              ? () {
                  final startDay = _endRowStartDay[keyId];
                  final endDay = math.max(startDay, _endRowEndDay[keyId]);
                  return MzTimelineBar(
                    start: mzDateOfDay(startDay),
                    end: mzDateOfDay(endDay),
                  );
                }()
              : null)
        : switch (barOf(row)) {
            final MzTimelineBar bar => bar,
            _ => null,
          };
    final draft = _controller.barDraft.value;
    if (bar == null || draft == null || draft.key != key) return bar;
    final draftStart = draft.start;
    final draftEnd = math.max(draftStart, draft.end);
    return MzTimelineBar(
      start: mzDateOfDay(draftStart),
      end: mzDateOfDay(draftEnd),
      label: bar.label,
      milestone: bar.milestone,
    );
  }

  Rect _cellRect(int row) {
    final (top, bottom) = _verticalSpanOf(row);
    return Rect.fromLTRB(0, top, _controller.contentWidth, bottom);
  }

  Rect _barRectFromDays(int startDay, int endDay, bool milestone, Rect cell) {
    final end = math.max(endDay + 1, startDay + 1);
    final barHeight = _style.barHeight!;
    final scaled = math.max(barHeight, _textScaler.scale(barHeight));
    final maxHeight = math.max<double>(0, cell.height - 4);
    final h = math.min(scaled, maxHeight);
    final top = cell.center.dy - h / 2;
    if (milestone) {
      final cx = cell.left + _controller.xOfDay(startDay + 0.5);
      return Rect.fromLTWH(cx - h / 2, top, h, h);
    }
    return Rect.fromLTRB(
      cell.left + _controller.xOfDay(startDay),
      top,
      cell.left + _controller.xOfDay(end),
      top + h,
    );
  }

  /// Lazily ensures link [i]'s geometry is fresh for the current frame.
  void _ensureRouted(int i) {
    final fromK = _linkFromKey[i];
    final toK = _linkToKey[i];
    var needRoute = _linkRouteGen[i] != _routeGen;
    if (_linkDataGen[i] != _dataGen) {
      _linkDataGen[i] = _dataGen;
      if (_refreshKeyData(fromK)) needRoute = true;
      if (toK != fromK && _refreshKeyData(toK)) needRoute = true;
      if (_linkRouteGen[i] != _routeGen) needRoute = true;
    } else if (needRoute) {
      _ensureKeyGeometry(fromK);
      if (toK != fromK) _ensureKeyGeometry(toK);
    }
    if (needRoute) {
      _route(i);
      _linkRouteGen[i] = _routeGen;
    }
  }

  /// Routes line [i] from its cached endpoint bounds.
  void _route(int i) {
    _routes++;
    final fromK = _linkFromKey[i];
    final toK = _linkToKey[i];
    if (_endValid[fromK] == 0 || _endValid[toK] == 0) {
      _count[i] = 0;
      return;
    }
    final ab = fromK * 4;
    final bb = toK * 4;
    final aLeft = _endBounds[ab];
    final aTop = _endBounds[ab + 1];
    final aRight = _endBounds[ab + 2];
    final aBottom = _endBounds[ab + 3];
    final bLeft = _endBounds[bb];
    final bTop = _endBounds[bb + 1];
    final bRight = _endBounds[bb + 2];
    final bBottom = _endBounds[bb + 3];

    const gap = 8.0;
    final type = _links[i].type;
    final y1 = (aTop + aBottom) / 2;
    final y2 = (bTop + bBottom) / 2;
    final x1 = type.fromEnd ? aRight : aLeft;
    final x2 = type.toEnd ? bRight : bLeft;
    final exit = x1 + (type.fromEnd ? gap : -gap);
    final entry = x2 + (type.toEnd ? gap : -gap);
    final base = i * _kStride;
    final p = _points;
    final direct =
        type.fromEnd == type.toEnd ||
        (type.fromEnd ? exit <= entry : exit >= entry);
    if (direct) {
      final x = type.fromEnd == type.toEnd
          ? (type.fromEnd ? math.max(exit, entry) : math.min(exit, entry))
          : exit;
      p
        ..[base] = x1
        ..[base + 1] = y1
        ..[base + 2] = x
        ..[base + 3] = y1
        ..[base + 4] = x
        ..[base + 5] = y2
        ..[base + 6] = x2
        ..[base + 7] = y2;
      _count[i] = 4;
    } else {
      final mid = y1 == y2
          ? aBottom + 6
          : y2 >= y1
          ? (aBottom + bTop) / 2
          : (aTop + bBottom) / 2;
      p
        ..[base] = x1
        ..[base + 1] = y1
        ..[base + 2] = exit
        ..[base + 3] = y1
        ..[base + 4] = exit
        ..[base + 5] = mid
        ..[base + 6] = entry
        ..[base + 7] = mid
        ..[base + 8] = entry
        ..[base + 9] = y2
        ..[base + 10] = x2
        ..[base + 11] = y2;
      _count[i] = 6;
    }
    final conflict = switch (type) {
      MzTimelineLinkType.finishToStart => x2 < x1 - 0.5,
      MzTimelineLinkType.startToStart => bLeft < aLeft - 0.5,
      MzTimelineLinkType.finishToFinish => bRight < aRight - 0.5,
      MzTimelineLinkType.startToFinish => bRight < aLeft - 0.5,
    };
    _conflict[i] = conflict ? 1 : 0;
    var left = double.infinity;
    var top = double.infinity;
    var right = double.negativeInfinity;
    var bottom = double.negativeInfinity;
    final count = _count[i];
    for (var k = 0; k < count; k++) {
      final x = p[base + k * 2];
      final y = p[base + k * 2 + 1];
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
    }
    _bounds
      ..[i * 4] = left
      ..[i * 4 + 1] = top
      ..[i * 4 + 2] = right
      ..[i * 4 + 3] = bottom;
  }

  // ---------------------------------------------------------------------
  // Pointer
  // ---------------------------------------------------------------------

  /// The line painted last within [tolerance] px of [position], topmost first.
  MzTimelineLink? _linkAt(
    Offset position, {
    double tolerance = _kMouseHitTolerance,
  }) {
    final x = position.dx - _dx;
    final y = position.dy - _dy;
    final tolSq = tolerance * tolerance;
    for (var k = _shownCount - 1; k >= 0; k--) {
      final i = _shown[k];
      final b = i * 4;
      if (x < _bounds[b] - tolerance ||
          x > _bounds[b + 2] + tolerance ||
          y < _bounds[b + 1] - tolerance ||
          y > _bounds[b + 3] + tolerance) {
        continue;
      }
      final base = i * _kStride;
      final n = _count[i];
      for (var j = 1; j < n; j++) {
        final at = base + j * 2;
        if (_distanceSquared(
              x,
              y,
              _points[at - 2],
              _points[at - 1],
              _points[at],
              _points[at + 1],
            ) <=
            tolSq) {
          return _links[i];
        }
      }
    }
    return null;
  }

  /// Squared distance from (x, y) to segment (ax, ay) -> (bx, by).
  static double _distanceSquared(
    double x,
    double y,
    double ax,
    double ay,
    double bx,
    double by,
  ) {
    final abx = bx - ax;
    final aby = by - ay;
    final length = abx * abx + aby * aby;
    final t = length == 0
        ? 0.0
        : (((x - ax) * abx + (y - ay) * aby) / length).clamp(0.0, 1.0);
    final dx = x - (ax + abx * t);
    final dy = y - (ay + aby * t);
    return dx * dx + dy * dy;
  }

  MzTimelineEdits? _editsFor(MzTimelineEditing editing) {
    final barOf = _barOf;
    if (barOf == null) return null;
    if (_cachedEdits != null &&
        identical(_cachedEditing, editing) &&
        identical(_cachedEditsBarOf, barOf)) {
      return _cachedEdits;
    }
    _cachedEditing = editing;
    _cachedEditsBarOf = barOf;
    return _cachedEdits = MzTimelineEdits(_controller, editing, (row) {
      if (row < 0 || (_rowCount != null && row >= _rowCount!)) return null;
      return switch (barOf(row)) {
        final MzTimelineBar bar => bar,
        _ => null,
      };
    });
  }

  bool _barClaims(Offset position, {bool touch = false}) {
    final editing = _controller.attachedColumn?.editing;
    if (editing == null) return false;
    final edits = _editsFor(editing);
    if (edits == null) return false;
    final row = _rowAtContentY(position.dy - _dy);
    if (row < 0) return false;
    return mzTimelineBarClaims(
      edits,
      row,
      _cellRect(row).translate(_dx, _dy),
      position,
      touch: touch,
    );
  }

  /// Whether [position] falls within the bar's body or its touch resize
  /// handle (as opposed to only its outer touch link-dot halo, which handles
  /// drags/long-presses rather than taps).
  bool _barTapClaims(Offset position, {required bool touch}) {
    if (_barClaims(position)) return true;
    if (!touch) return false;
    final editing = _controller.attachedColumn?.editing;
    final barOf = _barOf;
    if (editing == null || barOf == null) return false;
    final row = _rowAtContentY(position.dy - _dy);
    if (row < 0) return false;
    final bar = switch (barOf(row)) {
      final MzTimelineBar b => b,
      _ => null,
    };
    if (bar == null) return false;
    final cell = _cellRect(row).translate(_dx, _dy);
    final box = mzTimelineBarRect(
      _controller,
      _style.barHeight!,
      cell,
      bar,
      textScaler: _textScaler,
    );
    final vPad = math.max<double>(4, (44 - box.height) / 2);
    if (position.dy < box.top - vPad || position.dy > box.bottom + vPad) {
      return false;
    }
    return position.dx >= box.left - 2 && position.dx <= box.right + 2;
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    _hitMouse = false;
    if (!size.contains(position) || onLinkTap == null || _shownCount == 0) {
      return false;
    }
    final clip = _bodyClip();
    if (clip.isEmpty || !clip.contains(position)) return false;
    // Precise mouse band: opaque hit when not claimed by a bar end/dot.
    // When only a bar's wider touch handle/dot claims this point, add
    // transparently so mouse clicks still hit the link while touch gestures
    // pass through to the bar underneath (#20 P1-6).
    if (_linkAt(position) != null) {
      if (_barClaims(position)) return false;
      _hitMouse = true;
      result.add(BoxHitTestEntry(this, position));
      return !_barClaims(position, touch: true);
    }
    // Wider touch band (44 px): add transparently so mouse hovers/clicks
    // pass straight through to rows underneath while touch taps receive
    // the wider WCAG 2.5.8 hit target in handleEvent unless claimed by a
    // bar's touch handle/dot.
    if (_linkAt(position, tolerance: _kTouchHitTolerance) != null &&
        !_barClaims(position, touch: true)) {
      result.add(BoxHitTestEntry(this, position));
    }
    return false;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerDownEvent) {
      final clip = _bodyClip();
      if (clip.isEmpty || !clip.contains(event.localPosition)) return;
      final touch = _kTouchKinds.contains(event.kind);
      final pos = event.localPosition;
      final onExactLink = _linkAt(pos) != null;
      final claimed = touch
          ? (onExactLink
                ? _barTapClaims(pos, touch: true)
                : _barClaims(pos, touch: true))
          : _barClaims(pos);
      final tol = touch ? _kTouchHitTolerance : _kMouseHitTolerance;
      if ((onExactLink || _linkAt(pos, tolerance: tol) != null) && !claimed) {
        _tapTouch = touch;
        _tap.addPointer(event);
      }
    } else if (event is PointerHoverEvent && mzHovers(event.kind)) {
      final clip = _bodyClip();
      _hover(
        !clip.isEmpty && clip.contains(event.localPosition)
            ? _linkAt(event.localPosition)
            : null,
      );
    }
  }

  void _hover(MzTimelineLink? link) {
    if (link == _hovered) return;
    _hovered = link;
    markNeedsPaint();
  }

  void _tapUp(TapUpDetails details) {
    final pos = globalToLocal(details.globalPosition);
    final clip = _bodyClip();
    if (clip.isEmpty || !clip.contains(pos)) return;
    final tol = _tapTouch ? _kTouchHitTolerance : _kMouseHitTolerance;
    final link = _linkAt(pos, tolerance: tol);
    if (link != null) onLinkTap?.call(link, details.globalPosition);
  }

  @override
  MouseCursor get cursor => _hitMouse || _hovered != null
      ? SystemMouseCursors.click
      : MouseCursor.defer;

  @override
  PointerEnterEventListener? get onEnter => null;

  @override
  PointerExitEventListener? get onExit => (_) {
    _hitMouse = false;
    _hover(null);
  };

  @override
  bool get validForMouseTracker => attached;

  // ---------------------------------------------------------------------
  // Paint
  // ---------------------------------------------------------------------

  @override
  void paint(PaintingContext context, Offset offset) {
    _shownCount = 0;
    final draft = _controller.linkDraft.value;
    if (_links.isEmpty && draft == null) {
      _syncVisibleFocusAvailability();
      return;
    }
    if (!_place()) {
      _syncVisibleFocusAvailability();
      return;
    }
    final clip = _bodyClip();
    if (clip.isEmpty) {
      _syncVisibleFocusAvailability();
      return;
    }
    final canvas = context.canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..clipRect(clip);
    if (_links.isNotEmpty) {
      _prepareForPaint();
      _paintLines(canvas, clip);
    }
    _syncVisibleFocusAvailability();
    if (draft != null) _paintDraft(canvas, draft);
    _paintToday(canvas);
    canvas.restore();
  }

  /// Paints the lines in the buckets of the rows on screen that cross
  /// [clip], batched by `(color, strokeWidth, dashed)` into reusable paths.
  void _paintLines(Canvas canvas, Rect clip) {
    _seenLeft = clip.left - _dx - 16;
    _seenRight = clip.right - _dx + 16;
    _seenTop = -_dy - 16;
    _seenBottom = size.height - _dy + 16;
    _paintId++;
    final last = (_seenBottom / _kBucket).floor();
    for (var b = (_seenTop / _kBucket).floor(); b <= last; b++) {
      final bucket = _buckets[b];
      if (bucket == null) continue;
      bucket.forEach(_consider);
    }
    _long.forEach(_consider);
    if (_shownCount == 0) return;

    final style = _style;
    _strokeBatches.clear();
    _headBatches.clear();
    _poolUsed = 0;

    final showFocusHalo =
        _focusedLinkIndex >= 0 &&
        FocusManager.instance.highlightMode != FocusHighlightMode.touch;
    var focusedShown = false;

    for (var k = 0; k < _shownCount; k++) {
      final i = _shown[k];
      final link = _links[i];
      final isConflict = _conflict[i] != 0;
      if (showFocusHalo && i == _focusedLinkIndex) focusedShown = true;
      final color = isConflict
          ? style.linkConflictColor!
          : link.critical
          ? style.linkCriticalColor!
          : link.color ?? style.linkColor!;
      final width =
          style.linkWidth! +
          (link.critical ? 1 : 0) +
          (link == _hovered ? 1 : 0);
      final colorVal = color.toARGB32();
      final strokePath = _strokeBatches[(colorVal, width, isConflict)] ??=
          _acquirePath();
      if (isConflict) {
        _appendDashedLine(strokePath, i);
      } else {
        _appendSolidLine(strokePath, i);
      }
      final headPath = _headBatches[colorVal] ??= _acquirePath();
      final end = i * _kStride + (_count[i] - 1) * 2;
      _appendArrowHead(
        headPath,
        _points[end],
        _points[end + 1],
        pointsRight: !link.type.toEnd,
      );
    }

    canvas
      ..save()
      ..translate(_dx, _dy);
    if (focusedShown) {
      final focusPath = _acquirePath();
      _appendSolidLine(focusPath, _focusedLinkIndex);
      final surface = style.headerColor!;
      final preferred = style.linkCriticalColor!;
      final haloColor = mzTimelineContrastRatio(preferred, surface) >= 3.0
          ? preferred
          : mzTimelineContrastInk(surface);
      canvas.drawPath(
        focusPath,
        _stroke
          ..color = haloColor
          ..strokeWidth = style.linkWidth! + 6,
      );
    }
    for (final MapEntry(key: (colorVal, width, _), value: path)
        in _strokeBatches.entries) {
      canvas.drawPath(
        path,
        _stroke
          ..color = Color(colorVal)
          ..strokeWidth = width,
      );
    }
    for (final MapEntry(key: colorVal, value: path) in _headBatches.entries) {
      canvas.drawPath(path, _fill..color = Color(colorVal));
    }
    canvas.restore();
  }

  /// Lazily routes line [i] if needed and adds it to [_shown] when visible.
  void _consider(int i) {
    if (_stamp[i] == _paintId) return;
    _stamp[i] = _paintId;
    _ensureRouted(i);
    if (_count[i] == 0) return;
    final b = i * 4;
    if (_bounds[b] > _seenRight ||
        _bounds[b + 2] < _seenLeft ||
        _bounds[b + 1] > _seenBottom ||
        _bounds[b + 3] < _seenTop) {
      return;
    }
    if (_shownCount == _shown.length) {
      final nextLen = _shown.isEmpty ? 64 : _shown.length * 2;
      _shown = Int32List(nextLen)..setAll(0, _shown);
    }
    var k = _shownCount++;
    while (k > 0 && _shown[k - 1] > i) {
      _shown[k] = _shown[k - 1];
      k--;
    }
    _shown[k] = i;
  }

  static double _segLen(double dx, double dy) => dx == 0
      ? dy.abs()
      : dy == 0
      ? dx.abs()
      : math.sqrt(dx * dx + dy * dy);

  /// Appends line [i] with rounded corners into [path].
  void _appendSolidLine(Path path, int i) {
    final p = _points;
    final base = i * _kStride;
    final n = _count[i];
    path.moveTo(p[base], p[base + 1]);
    const radius = 4.0;
    for (var k = 1; k < n - 1; k++) {
      final at = base + k * 2;
      final px = p[at - 2];
      final py = p[at - 1];
      final cx = p[at];
      final cy = p[at + 1];
      final nx = p[at + 2];
      final ny = p[at + 3];
      final before = _segLen(cx - px, cy - py);
      final after = _segLen(nx - cx, ny - cy);
      final r = math.min(radius, math.min(before, after) / 2);
      final bx = before == 0 ? cx : cx - (cx - px) / before * r;
      final by = before == 0 ? cy : cy - (cy - py) / before * r;
      final ax = after == 0 ? cx : cx + (nx - cx) / after * r;
      final ay = after == 0 ? cy : cy + (ny - cy) / after * r;
      path
        ..lineTo(bx, by)
        ..quadraticBezierTo(cx, cy, ax, ay);
    }
    final last = base + (n - 1) * 2;
    path.lineTo(p[last], p[last + 1]);
  }

  /// Appends conflicting line [i] as a viewport-clipped dashed polyline into
  /// [path] (zero `PathMetrics` allocation, bounded to visible dashes,
  /// WCAG 1.4.1 non-color conflict encoding).
  void _appendDashedLine(Path path, int i) {
    final p = _points;
    final base = i * _kStride;
    final n = _count[i];
    const period = _kConflictDash + _kConflictGap;
    final clipL = _seenLeft - period;
    final clipR = _seenRight + period;
    final clipT = _seenTop - period;
    final clipB = _seenBottom + period;
    var phase = 0.0;
    for (var k = 1; k < n; k++) {
      final at = base + k * 2;
      final ax = p[at - 2];
      final ay = p[at - 1];
      final bx = p[at];
      final by = p[at + 1];
      if (!ax.isFinite || !ay.isFinite || !bx.isFinite || !by.isFinite) {
        continue;
      }
      final dx = bx - ax;
      final dy = by - ay;
      final len = _segLen(dx, dy);
      if (!len.isFinite || len <= 0) continue;

      // Liang-Barsky clip to visible content rect before stepping dashes so a
      // 5,000-row conflict link only emits visible dashes while preserving
      // exact dash phase.
      var t0 = 0.0;
      var t1 = 1.0;
      bool clipAxis(double pVal, double qVal) {
        if (pVal == 0) return qVal >= 0;
        final r = qVal / pVal;
        if (pVal < 0) {
          if (r > t1) return false;
          if (r > t0) t0 = r;
        } else {
          if (r < t0) return false;
          if (r < t1) t1 = r;
        }
        return true;
      }

      if (!clipAxis(-dx, ax - clipL) ||
          !clipAxis(dx, clipR - ax) ||
          !clipAxis(-dy, ay - clipT) ||
          !clipAxis(dy, clipB - ay)) {
        phase = (phase + len) % period;
        continue;
      }

      final ux = dx / len;
      final uy = dy / len;
      final sStart = t0 * len;
      final sEnd = t1 * len;
      var curPhase = (phase + sStart) % period;
      var s = sStart;
      while (s < sEnd) {
        if (curPhase < _kConflictDash) {
          final step = math.min(sEnd - s, _kConflictDash - curPhase);
          path
            ..moveTo(ax + ux * s, ay + uy * s)
            ..lineTo(ax + ux * (s + step), ay + uy * (s + step));
          s += step;
          curPhase += step;
        } else {
          final step = math.min(sEnd - s, period - curPhase);
          s += step;
          curPhase += step;
        }
        if (curPhase >= period - 1e-6) curPhase = 0;
      }
      phase = (phase + len) % period;
    }
  }

  static void _appendArrowHead(
    Path path,
    double x,
    double y, {
    required bool pointsRight,
  }) {
    final dir = pointsRight ? 1.0 : -1.0;
    path
      ..moveTo(x, y)
      ..lineTo(x - 6 * dir, y - 4)
      ..lineTo(x - 6 * dir, y + 4)
      ..close();
  }

  /// Today's line over the lines, so nothing covers it.
  void _paintToday(Canvas canvas) {
    final visible = _controller.visibleExtent;
    if (visible == null) return;
    final x =
        _controller.bodyStart -
        visible.start +
        _controller.xOfDay(_controller.todayDay + 0.5);
    canvas.drawRect(
      Rect.fromLTRB(x - 1, 0, x + 1, size.height),
      _fill..color = _style.todayColor!,
    );
  }

  /// The timeline's part of the body: between the pinned columns on
  /// either side, or [Rect.zero] when the timeline column is hidden,
  /// pinned, or not yet laid out.
  Rect _bodyClip() {
    if (_controller.visibleExtent == null) return Rect.zero;
    final start = _controller.bodyStart;
    return Rect.fromLTRB(
      start,
      0,
      math.max(start, _controller.bodyEnd),
      size.height,
    );
  }

  void _paintDraft(Canvas canvas, MzTimelineLinkDraft draft) {
    final a = Rect.fromPoints(
      globalToLocal(draft.source.topLeft),
      globalToLocal(draft.source.bottomRight),
    );
    const gap = 10.0;
    final start = draft.fromEnd
        ? Offset(a.right + gap, a.center.dy)
        : Offset(a.left - gap, a.center.dy);
    final end = globalToLocal(draft.pointer);
    final color = _style.linkCriticalColor!;
    final row = _rowAtContentY(end.dy - _dy);
    final from = draft.fromRow;
    final bar = row < 0 || row == from || _barOf == null
        ? null
        : _barAt(row, null, null);
    if (bar != null && _controller.visibleExtent != null) {
      final b = mzTimelineBarRect(
        _controller,
        _style.barHeight!,
        _cellRect(row).translate(_dx, _dy),
        bar,
        textScaler: _textScaler,
      );
      if (b.inflate(4).contains(end)) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            b.inflate(2),
            Radius.circular(_style.barRadius! + 2),
          ),
          _stroke
            ..color = color
            ..strokeWidth = 2,
        );
      }
    }
    canvas
      ..drawLine(
        start,
        end,
        _stroke
          ..color = color
          ..strokeWidth = _style.linkWidth! + 0.5,
      )
      ..drawCircle(start, 4, _fill..color = color);
  }

  // ---------------------------------------------------------------------
  // Semantics (lazy via MzLazySemanticsMixin; 0 allocations when off)
  // ---------------------------------------------------------------------

  void _populateShownForQuery() {
    _shownCount = 0;
    if (_links.isEmpty || !hasSize || !_place()) return;
    final clip = _bodyClip();
    if (clip.isEmpty) return;
    _prepareForPaint();
    _seenLeft = clip.left - _dx - 16;
    _seenRight = clip.right - _dx + 16;
    _seenTop = -_dy - 16;
    _seenBottom = size.height - _dy + 16;
    _paintId++;
    final last = (_seenBottom / _kBucket).floor();
    for (var b = (_seenTop / _kBucket).floor(); b <= last; b++) {
      final bucket = _buckets[b];
      if (bucket == null) continue;
      bucket.forEach(_consider);
    }
    _long.forEach(_consider);
  }

  @override
  void clearSemantics() {
    super.clearSemantics();
    _linkNodes = {};
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (!shouldResolveSemantics) return;
    if (_links.isEmpty || !hasSize) return;
    final clip = _bodyClip();
    if (clip.isEmpty) return;
    config
      ..isSemanticBoundary = true
      ..explicitChildNodes = true
      ..label = _labels.linksOverlayLabel
      ..textDirection = _textDirection;
    final resolver = _semantics;
    if (resolver != null && !resolver.isDisabled) {
      resolver.applyTo(
        config,
        MzTimelineLinksOverlayTarget(columnId: _columnId, scopeId: _scopeId),
        textDirection: _textDirection,
        preserveRole: true,
        preserveBoundary: true,
      );
    }
  }

  static Rect _ensureMinTapTarget(Rect rect, Rect bounds) {
    const minSize = 48.0;
    final w = math.max(rect.width, math.min(minSize, bounds.width));
    final h = math.max(rect.height, math.min(minSize, bounds.height));
    final maxLeft = math.max(bounds.left, bounds.right - w);
    final maxTop = math.max(bounds.top, bounds.bottom - h);
    final left = (rect.center.dx - w / 2).clamp(bounds.left, maxLeft);
    final top = (rect.center.dy - h / 2).clamp(bounds.top, maxTop);
    return Rect.fromLTWH(left, top, w, h);
  }

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    if (!shouldResolveSemantics || _links.isEmpty || !hasSize) {
      _linkNodes = {};
      super.assembleSemanticsNode(node, config, const []);
      return;
    }
    final clip = _bodyClip();
    if (clip.isEmpty) {
      _linkNodes = {};
      super.assembleSemanticsNode(node, config, const []);
      return;
    }
    if (!_indexed || _reread) {
      _populateShownForQuery();
    }
    final resolver = _semantics;
    final activeResolver = resolver != null && !resolver.isDisabled
        ? resolver
        : null;
    final overlayBounds = Offset.zero & size;
    final nodes = <SemanticsNode>[];
    final kept = <int, SemanticsNode>{};
    for (var k = 0; k < _shownCount; k++) {
      final i = _shown[k];
      final b = i * 4;
      final clippedRect = Rect.fromLTRB(
        _bounds[b] + _dx,
        _bounds[b + 1] + _dy,
        _bounds[b + 2] + _dx,
        _bounds[b + 3] + _dy,
      ).inflate(4).intersect(clip);
      if (clippedRect.isEmpty) continue;
      final link = _links[i];
      final isConflict = _conflict[i] != 0;
      final linkRect = _onLinkTap != null
          ? _ensureMinTapTarget(clippedRect, overlayBounds)
          : clippedRect;
      final linkConfig = SemanticsConfiguration()
        ..isSemanticBoundary = true
        ..label = _labelForLink(i)
        ..textDirection = _textDirection;
      if (_onLinkTap != null) {
        linkConfig
          ..isButton = true
          ..isFocused = _focusedLinkIndex == i
          ..onFocus = () {
            focusedLinkIndex = i;
            onRequestFocus?.call();
          }
          ..onTap = () {
            _onLinkTap?.call(link, localToGlobal(clippedRect.center));
          };
      }
      if (activeResolver != null) {
        activeResolver.applyTo(
          linkConfig,
          MzTimelineLinkTarget(
            columnId: _columnId,
            linkIndex: i,
            from: link.from,
            to: link.to,
            type: link.type,
            critical: link.critical,
            conflict: isConflict,
            scopeId: _scopeId,
          ),
          textDirection: _textDirection,
          preserveRole: true,
          preserveBoundary: true,
        );
      }
      final linkNode = kept[i] =
          (_linkNodes[i] ?? SemanticsNode(showOnScreen: showOnScreen))
            ..rect = linkRect;
      MzLazySemanticsMixin.markDirtyIfIdentifierChanged(linkNode, linkConfig);
      linkNode.updateWith(config: linkConfig);
      nodes.add(linkNode);
    }
    _linkNodes = kept;
    super.assembleSemanticsNode(node, config, nodes);
  }
}
