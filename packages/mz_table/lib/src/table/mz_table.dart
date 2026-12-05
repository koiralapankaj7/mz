import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/cells/mz_cell_marks.dart';
import 'package:mz_table/src/cells/mz_cell_tooltips.dart';
import 'package:mz_table/src/clipboard/mz_table_clipboard.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_hiding.dart';
import 'package:mz_table/src/columns/mz_column_menu.dart';
import 'package:mz_table/src/columns/mz_column_reordering.dart';
import 'package:mz_table/src/columns/mz_column_resizing.dart';
import 'package:mz_table/src/context_menu/mz_table_context_menu.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/filtering/mz_table_filtering.dart';
import 'package:mz_table/src/footer/mz_table_footer.dart';
import 'package:mz_table/src/grouping/mz_table_grouping.dart';
import 'package:mz_table/src/header/mz_table_header.dart';
import 'package:mz_table/src/navigation/mz_table_intents.dart';
import 'package:mz_table/src/navigation/mz_table_navigation.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rows/mz_row_details.dart';
import 'package:mz_table/src/rows/mz_row_gestures.dart';
import 'package:mz_table/src/rows/mz_row_reordering.dart';
import 'package:mz_table/src/rows/mz_row_swiping.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/rows/mz_table_placeholder.dart';
import 'package:mz_table/src/rows/mz_table_tree.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart';
import 'package:mz_table/src/selection/mz_table_selection.dart';
import 'package:mz_table/src/sorting/mz_table_sorting.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_controller.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';
import 'package:mz_table/src/theme/mz_table_theme.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

/// A scrolling table: a header row, the [delegate]'s rows in [columns]
/// and an optional footer, in a box of its own.
///
/// It is `CustomScrollView(slivers: [MzSliverTable(...)])`, as `ListView`
/// is a `CustomScrollView` over a `SliverList` (widgets/scroll_view.dart),
/// inside the theme's surface (`MzTableThemeData.surface`), so the box and
/// the sliver forms run one code path. The scroll-view parameters are
/// `ListView`'s; the table's are [MzSliverTable]'s.
class MzTable extends StatelessWidget {
  /// A table of [delegate]'s rows in [columns].
  const MzTable({
    required this.delegate,
    required this.columns,
    super.key,
    this.verticalDetails = const ScrollableDetails.vertical(),
    this.horizontalDetails,
    this.leadingAreaDetails,
    this.trailingAreaDetails,
    this.header = const MzTableHeader(),
    this.footer,
    this.itemExtent,
    this.itemExtentBuilder,
    this.estimatedItemExtent,
    this.estimatedGroupRowExtent,
    this.style,
    this.pinning,
    this.gestures,
    this.selection,
    this.sorting,
    this.filtering,
    this.cellMarks,
    this.rowSwiping,
    this.tooltips,
    this.mergedCells,
    this.emptyBuilder,
    this.emptyHasScrollBody = false,
    this.foregroundBuilder,
    this.performance = const MzTablePerformance(),
    this.mountOverFrames = false,
    this.primary,
    this.shrinkWrap = false,
    this.cacheExtent,
    this.clipBehavior = Clip.hardEdge,
    this.dragStartBehavior = DragStartBehavior.start,
    this.keyboardDismissBehavior,
    this.restorationId,
    this.scrollBehavior,
    this.hitTestBehavior = HitTestBehavior.opaque,
    this.controller,
    this.focusNode,
    this.autofocus = false,
    this.navigation,
    this.clipboard,
    this.editing,
    this.grouping,
    this.tree,
    this.rowDetails,
    this.placeholder,
    this.contextMenuBuilder,
    this.contextMenuAnimationStyle,
    this.columnMenu,
    this.columnResizing,
    this.columnReordering,
    this.columnHiding,
    this.rowReordering,
  });

  /// A table of [rowCount] data rows, read by index, as
  /// `ListView.builder`; see [MzSliverTable.builder].
  MzTable.builder({
    required int rowCount,
    required this.columns,
    Object? Function(int index)? rowKey,
    int? Function(Object key)? indexOfRowKey,
    Iterable<int>? Function(Object columnId)? fitRows,
    MzTreeNode? Function(int index)? treeAt,
    Object? dataVersion,
    super.key,
    this.verticalDetails = const ScrollableDetails.vertical(),
    this.horizontalDetails,
    this.leadingAreaDetails,
    this.trailingAreaDetails,
    this.header = const MzTableHeader(),
    this.footer,
    this.itemExtent,
    this.itemExtentBuilder,
    this.estimatedItemExtent,
    this.estimatedGroupRowExtent,
    this.style,
    this.pinning,
    this.gestures,
    this.selection,
    this.sorting,
    this.filtering,
    this.cellMarks,
    this.rowSwiping,
    this.tooltips,
    this.mergedCells,
    this.emptyBuilder,
    this.emptyHasScrollBody = false,
    this.foregroundBuilder,
    this.performance = const MzTablePerformance(),
    this.mountOverFrames = false,
    this.primary,
    this.shrinkWrap = false,
    this.cacheExtent,
    this.clipBehavior = Clip.hardEdge,
    this.dragStartBehavior = DragStartBehavior.start,
    this.keyboardDismissBehavior,
    this.restorationId,
    this.scrollBehavior,
    this.hitTestBehavior = HitTestBehavior.opaque,
    this.controller,
    this.focusNode,
    this.autofocus = false,
    this.navigation,
    this.clipboard,
    this.editing,
    this.grouping,
    this.tree,
    this.rowDetails,
    this.placeholder,
    this.contextMenuBuilder,
    this.contextMenuAnimationStyle,
    this.columnMenu,
    this.columnResizing,
    this.columnReordering,
    this.columnHiding,
    this.rowReordering,
  }) : delegate = MzTableBuilderDelegate(
         rowCount: rowCount,
         rowKey: rowKey,
         indexOfRowKey: indexOfRowKey,
         fitRows: fitRows,
         treeAt: treeAt,
         dataVersion: dataVersion,
       );

  /// See [MzSliverTable.delegate].
  final MzTableDelegate delegate;

  /// See [MzSliverTable.columns].
  final List<MzColumnNode> columns;

  /// The vertical scrolling: direction, controller and physics, as a
  /// `TwoDimensionalScrollView`'s `verticalDetails`.
  final ScrollableDetails verticalDetails;

  /// See [MzSliverTable.horizontalDetails].
  final ScrollableDetails? horizontalDetails;

  /// See [MzSliverTable.leadingAreaDetails].
  final ScrollableDetails? leadingAreaDetails;

  /// See [MzSliverTable.trailingAreaDetails].
  final ScrollableDetails? trailingAreaDetails;

  /// See [MzSliverTable.header].
  final MzTableHeader? header;

  /// See [MzSliverTable.footer].
  final MzTableFooter? footer;

  /// See [MzSliverTable.itemExtent].
  final double? itemExtent;

  /// See [MzSliverTable.itemExtentBuilder].
  final MzTableItemExtentBuilder? itemExtentBuilder;

  /// See [MzSliverTable.estimatedItemExtent].
  final double? estimatedItemExtent;

  /// See [MzSliverTable.estimatedGroupRowExtent].
  final double? estimatedGroupRowExtent;

  /// See [MzSliverTable.style].
  final MzTableStyle? style;

  /// See [MzSliverTable.pinning].
  final MzTablePinning? pinning;

  /// See [MzSliverTable.gestures].
  final MzTableGestures? gestures;

  /// See [MzSliverTable.selection].
  final MzTableSelection? selection;

  /// See [MzSliverTable.sorting].
  final MzTableSorting? sorting;

  /// See [MzSliverTable.filtering].
  final MzTableFiltering? filtering;

  /// See [MzSliverTable.cellMarks].
  final MzCellMarks? cellMarks;

  /// See [MzSliverTable.rowSwiping].
  final MzRowSwiping? rowSwiping;

  /// See [MzSliverTable.tooltips].
  final MzCellTooltips? tooltips;

  /// See [MzSliverTable.mergedCells].
  final MzMergedCells? mergedCells;

  /// See [MzSliverTable.emptyBuilder].
  final WidgetBuilder? emptyBuilder;

  /// See [MzSliverTable.emptyHasScrollBody].
  final bool emptyHasScrollBody;

  /// See [MzSliverTable.foregroundBuilder].
  final WidgetBuilder? foregroundBuilder;

  /// See [MzSliverTable.performance].
  final MzTablePerformance performance;

  /// See [MzSliverTable.mountOverFrames].
  final bool mountOverFrames;

  /// See [ScrollView.primary].
  final bool? primary;

  /// See [ScrollView.shrinkWrap].
  final bool shrinkWrap;

  /// See [ScrollView.scrollCacheExtent].
  final double? cacheExtent;

  /// See [ScrollView.clipBehavior].
  final Clip clipBehavior;

  /// See [ScrollView.dragStartBehavior].
  final DragStartBehavior dragStartBehavior;

  /// See [ScrollView.keyboardDismissBehavior].
  final ScrollViewKeyboardDismissBehavior? keyboardDismissBehavior;

  /// See [ScrollView.restorationId].
  final String? restorationId;

  /// See [ScrollView.scrollBehavior].
  final ScrollBehavior? scrollBehavior;

  /// See [ScrollView.hitTestBehavior].
  final HitTestBehavior hitTestBehavior;

  /// See [MzSliverTable.controller].
  final MzTableController? controller;

  /// See [MzSliverTable.focusNode].
  final FocusNode? focusNode;

  /// See [MzSliverTable.autofocus].
  final bool autofocus;

  /// See [MzSliverTable.navigation].
  final MzTableNavigation? navigation;

  /// See [MzSliverTable.clipboard].
  final MzTableClipboard? clipboard;

  /// See [MzSliverTable.editing].
  final MzTableEditing? editing;

  /// See [MzSliverTable.grouping].
  final MzTableGrouping? grouping;

  /// See [MzSliverTable.tree].
  final MzTableTree? tree;

  /// See [MzSliverTable.rowDetails].
  final MzRowDetails? rowDetails;

  /// See [MzSliverTable.placeholder].
  final MzTablePlaceholder? placeholder;

  /// See [MzSliverTable.contextMenuBuilder].
  final MzTableContextMenuBuilder? contextMenuBuilder;

  /// See [MzSliverTable.contextMenuAnimationStyle].
  final AnimationStyle? contextMenuAnimationStyle;

  /// See [MzSliverTable.columnMenu].
  final MzColumnMenu? columnMenu;

  /// See [MzSliverTable.columnResizing].
  final MzColumnResizing? columnResizing;

  /// See [MzSliverTable.columnReordering].
  final MzColumnReordering? columnReordering;

  /// See [MzSliverTable.columnHiding].
  final MzColumnHiding? columnHiding;

  /// See [MzSliverTable.rowReordering].
  final MzRowReordering? rowReordering;

  /// The keys of a table on this platform, as `DefaultTextEditingShortcuts`
  /// binds a text field's: the arrows (Shift extends the range, Ctrl/Cmd
  /// goes to the data edge), Page Up / Down, Home / End, Tab, Enter,
  /// Escape, Space, F2, the menu key and Shift+F10, Delete / Backspace and
  /// the command keys. `MzTableNavigation.shortcuts` binds keys over them.
  static Map<ShortcutActivator, Intent> get defaultShortcuts =>
      mzTableShortcutsFor(defaultTargetPlatform);

  /// [defaultShortcuts] on [platform]: Cmd on Apple platforms, else Ctrl.
  static Map<ShortcutActivator, Intent> defaultShortcutsFor(
    TargetPlatform platform,
  ) => mzTableShortcutsFor(platform);

  @override
  Widget build(BuildContext context) {
    assert(
      axisDirectionToAxis(verticalDetails.direction) == Axis.vertical,
      'MzTable.verticalDetails must be vertical: its direction is down or up',
    );
    assert(
      horizontalDetails == null ||
          axisDirectionToAxis(horizontalDetails!.direction) == Axis.horizontal,
      'MzTable.horizontalDetails must be horizontal: its direction is right '
      'or left',
    );
    final theme = MzTableTheme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final scaled = mzTableThemeWithTextScale(
      theme,
      DefaultTextStyle.of(context).style,
      scaler,
    );
    final metrics = mzHeaderMetricsOf(columns);
    final rows = scrollBehavior ?? ScrollConfiguration.of(context);
    final textDirection = Directionality.of(context);
    Widget table = _sliver;
    if (theme.scrollbars != null || scrollBehavior != null) {
      table = ScrollConfiguration(behavior: rows, child: table);
    }
    return _MzTableBounds(
      shrinkWrap: shrinkWrap,
      child: MzTableScrollbarHost(
        theme: theme,
        rowsBehavior: rows,
        customScrollBehavior: scrollBehavior,
        verticalController: verticalDetails.controller,
        primary: primary,
        topInset: _pinnedTop(scaled, scaler, metrics),
        headerInset: _headerTop(scaled, scaler, metrics),
        autoHeader: header != null && (header!.autoHeight) && (header!.pinned),
        bottomInset: _pinnedBottom(scaled),
        hasTrailingPin: _hasColumn(
          columns,
          (c) =>
              !c.hidden && (c.pin == .trailing || c.pin == .trailingScrollArea),
        ),
        hasScrollArea: _hasColumn(
          columns,
          (c) => c.pin == .leadingScrollArea || c.pin == .trailingScrollArea,
        ),
        shrinkWrap: shrinkWrap,
        surfaceBuilder: (child) => MzTableSurface(
          surface: theme.surface,
          textDirection: textDirection,
          child: child,
        ),
        scrollViewBuilder: ({controller, primary, behavior}) =>
            CustomScrollView(
              controller: controller,
              scrollBehavior: behavior,
              physics: verticalDetails.physics,
              reverse: axisDirectionIsReversed(verticalDetails.direction),
              primary: primary,
              shrinkWrap: shrinkWrap,
              scrollCacheExtent: cacheExtent == null
                  ? null
                  : ScrollCacheExtent.pixels(cacheExtent!),
              clipBehavior: clipBehavior,
              dragStartBehavior: dragStartBehavior,
              keyboardDismissBehavior: keyboardDismissBehavior,
              restorationId: restorationId,
              hitTestBehavior: hitTestBehavior,
              // Screen readers hear how many rows the table scrolls through.
              semanticChildCount: delegate.rowCount,
              slivers: [table],
            ),
      ),
    );
  }

  /// The table's rows: the sliver it hands every setting but the scroll
  /// view's.
  MzSliverTable get _sliver => MzSliverTable(
    delegate: delegate,
    columns: columns,
    horizontalDetails: horizontalDetails,
    leadingAreaDetails: leadingAreaDetails,
    trailingAreaDetails: trailingAreaDetails,
    header: header,
    footer: footer,
    itemExtent: itemExtent,
    itemExtentBuilder: itemExtentBuilder,
    estimatedItemExtent: estimatedItemExtent,
    estimatedGroupRowExtent: estimatedGroupRowExtent,
    style: style,
    pinning: pinning,
    gestures: gestures,
    selection: selection,
    sorting: sorting,
    filtering: filtering,
    cellMarks: cellMarks,
    rowSwiping: rowSwiping,
    tooltips: tooltips,
    mergedCells: mergedCells,
    emptyBuilder: emptyBuilder,
    emptyHasScrollBody: emptyHasScrollBody,
    foregroundBuilder: foregroundBuilder,
    performance: performance,
    mountOverFrames: mountOverFrames,
    controller: controller,
    focusNode: focusNode,
    autofocus: autofocus,
    navigation: navigation,
    clipboard: clipboard,
    editing: editing,
    grouping: grouping,
    tree: tree,
    rowDetails: rowDetails,
    placeholder: placeholder,
    contextMenuBuilder: contextMenuBuilder,
    contextMenuAnimationStyle: contextMenuAnimationStyle,
    columnMenu: columnMenu,
    columnResizing: columnResizing,
    columnReordering: columnReordering,
    columnHiding: columnHiding,
    rowReordering: rowReordering,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    final sliver = DiagnosticPropertiesBuilder();
    _sliver.debugFillProperties(sliver);
    final shared = sliver.properties;
    final own = shared.indexWhere((p) => p.name == 'controller');
    final a = properties.add;
    properties.properties.addAll(shared.take(2));
    a(DiagnosticsProperty('verticalDetails', verticalDetails));
    properties.properties.addAll(shared.sublist(2, own));
    a(
      FlagProperty(
        'primary',
        value: primary,
        ifTrue: 'primary',
        ifFalse: 'not primary',
      ),
    );
    a(FlagProperty('shrinkWrap', value: shrinkWrap, ifTrue: 'shrink-wrap'));
    a(DoubleProperty('cacheExtent', cacheExtent, defaultValue: null));
    a(EnumProperty('clipBehavior', clipBehavior, defaultValue: Clip.hardEdge));
    a(
      EnumProperty(
        'dragStartBehavior',
        dragStartBehavior,
        defaultValue: DragStartBehavior.start,
      ),
    );
    a(
      EnumProperty(
        'keyboardDismissBehavior',
        keyboardDismissBehavior,
        defaultValue: null,
      ),
    );
    a(StringProperty('restorationId', restorationId, defaultValue: null));
    a(
      DiagnosticsProperty('scrollBehavior', scrollBehavior, defaultValue: null),
    );
    a(
      EnumProperty(
        'hitTestBehavior',
        hitTestBehavior,
        defaultValue: HitTestBehavior.opaque,
      ),
    );
    properties.properties.addAll(shared.skip(own));
  }
}

extension on MzTable {
  double _top(
    MzTableThemeData scaled,
    TextScaler scaler,
    ({double headerExtent, int bandDepth}) metrics, {
    required MzTableHeader? header,
    MzTableFiltering? filtering,
    int lead = 0,
    bool extents = false,
  }) => mzPinnedTopExtent(
    header: header,
    filtering: filtering,
    headerExtent: metrics.headerExtent,
    bandDepth: metrics.bandDepth,
    theme: scaled,
    scaler: scaler,
    delegate: delegate,
    leadingRows: lead,
    itemExtent: extents ? itemExtent : null,
    itemExtentBuilder: extents ? itemExtentBuilder : null,
  );

  /// The height of the rows that pin at the table's top
  /// ([mzPinnedTopExtent]), which the vertical bar's track stays under
  /// (O14); 0 when the header scrolls away.
  double _headerTop(
    MzTableThemeData scaled,
    TextScaler scaler,
    ({double headerExtent, int bandDepth}) metrics,
  ) => header != null && header!.pinned && header!.autoHeight
      ? _top(scaled, scaler, metrics, header: header)
      : 0;

  double _pinnedTop(
    MzTableThemeData scaled,
    TextScaler scaler,
    ({double headerExtent, int bandDepth}) metrics,
  ) {
    final pinHeader = header?.pinned ?? true;
    final lead = math.min(pinning?.leadingRowCount ?? 0, delegate.rowCount);
    if ((!pinHeader && lead == 0) ||
        (header == null && lead == 0 && !(filtering?.filterRow ?? false))) {
      return 0;
    }
    return _top(
      scaled,
      scaler,
      metrics,
      header: pinHeader ? header : null,
      filtering: pinHeader ? filtering : null,
      lead: lead,
      extents: true,
    );
  }

  /// The height of the rows that pin at the table's bottom (trailing pinned
  /// rows and [footer]), which the vertical bar clears when
  /// `verticalClearsPinnedRows` is true and the overlay horizontal bar sits
  /// above when `horizontalBeforeFooter` is true.
  double _pinnedBottom(MzTableThemeData scaled) {
    final count = delegate.rowCount;
    final lead = math.min(pinning?.leadingRowCount ?? 0, count);
    return mzPinnedBottomExtent(
      footer: footer,
      theme: scaled,
      delegate: delegate,
      trailingRows: math.min(pinning?.trailingRowCount ?? 0, count - lead),
      itemExtent: itemExtent,
      itemExtentBuilder: itemExtentBuilder,
    );
  }

  bool _hasColumn(List<MzColumnNode> nodes, bool Function(MzColumn) test) =>
      nodes.any(
        (node) => switch (node) {
          final MzColumn c => test(c),
          MzColumnGroup(:final children) => _hasColumn(children, test),
        },
      );
}

/// The table's surface (`MzTableThemeData.surface`): its fill and shadow
/// under the table, the table clipped to a rounded shape and the shape's
/// border over it, so the corners and the outline stay visible over rows
/// that paint opaque fills to the table's edges.
///
/// Stock widgets, always mounted (without a surface they paint nothing and
/// clip nothing), so a theme that adds or drops the surface leaves the rows
/// in place.
@internal
class MzTableSurface extends StatelessWidget {
  const MzTableSurface({
    required this.surface,
    required this.textDirection,
    required this.child,
    super.key,
  });

  final ShapeDecoration? surface;
  final TextDirection textDirection;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shape = surface?.shape;
    // Any shape but a plain rectangle clips the table.
    final clips =
        shape != null &&
        (shape is! RoundedRectangleBorder || shape.borderRadius != .zero);
    final outline = switch (shape) {
      null => null,
      OutlinedBorder(:final side) when side.style == .none => null,
      final s => ShapeDecoration(shape: s),
    };
    return DecoratedBox(
      decoration: surface ?? const _NoSurface(),
      child: DecoratedBox(
        decoration: outline ?? const _NoSurface(),
        position: .foreground,
        child: ClipPath(
          clipper: clips
              ? ShapeBorderClipper(shape: shape, textDirection: textDirection)
              : null,
          clipBehavior: clips ? .antiAlias : .none,
          child: child,
        ),
      ),
    );
  }
}

/// No surface: paints nothing and takes no hits.
class _NoSurface extends Decoration {
  const _NoSurface();

  @override
  bool hitTest(Size size, Offset position, {TextDirection? textDirection}) =>
      false;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => const _NoPainter();
}

class _NoPainter extends BoxPainter {
  const _NoPainter();

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {}
}

/// Says once what the table needs when it is given no width (or, but
/// shrink-wrapped, no height) to fill, as `RenderViewport` says it of an
/// unbounded viewport (rendering/viewport.dart), then takes the smallest
/// size its constraints allow, so the parent lays out with no errors of
/// its own from the viewports inside.
class _MzTableBounds extends SingleChildRenderObjectWidget {
  const _MzTableBounds({required this.shrinkWrap, required super.child});

  final bool shrinkWrap;

  @override
  _RenderMzTableBounds createRenderObject(BuildContext context) =>
      _RenderMzTableBounds(shrinkWrap: shrinkWrap);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMzTableBounds renderObject,
  ) => renderObject.shrinkWrap = shrinkWrap;
}

class _RenderMzTableBounds extends RenderProxyBox {
  _RenderMzTableBounds({required this._shrinkWrap});

  bool get shrinkWrap => _shrinkWrap;
  bool _shrinkWrap;
  set shrinkWrap(bool value) {
    if (value == _shrinkWrap) return;
    _shrinkWrap = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final error = _unbounded(constraints);
    if (error == null) return super.performLayout();
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: StackTrace.current,
        library: 'mz_table',
        context: ErrorDescription('while laying out an MzTable'),
      ),
    );
    size = constraints.smallest;
    child?.layout(BoxConstraints.tight(size));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _unbounded(constraints) == null
      ? super.computeDryLayout(constraints)
      : constraints.smallest;

  FlutterError? _unbounded(BoxConstraints constraints) {
    FlutterError error(String axis, String detail, String hint) =>
        FlutterError.fromParts([
          ErrorSummary('MzTable was given an unbounded $axis.'),
          ErrorDescription(detail),
          ErrorHint(hint),
        ]);
    if (!constraints.hasBoundedWidth) {
      return error(
        'width',
        'The table scrolls its columns sideways itself, so it fills the '
            'width it is given. In a horizontal scroll view or a Row it gets '
            'none.',
        'Give the table a width: leave out the horizontal scroll view, '
            'put the table in Expanded inside a Row, or in a SizedBox.',
      );
    }
    if (!constraints.hasBoundedHeight && !_shrinkWrap) {
      return error(
        'height',
        'The table scrolls its rows itself, so it fills the height it is '
            'given. In a vertical scroll view or a Column it gets none.',
        'Give the table a height: put it in Expanded inside a Column, or '
            'in a SizedBox, or shrink-wrap it.',
      );
    }
    return null;
  }
}
