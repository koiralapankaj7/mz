/// @docImport 'package:mz_slivers/mz_slivers.dart';
/// @docImport 'package:mz_table/src/navigation/mz_cell_cursor.dart';
/// @docImport 'package:mz_table/src/navigation/mz_table_navigation.dart';
/// @docImport 'package:mz_table/src/rendering/mz_table_node.dart';
library;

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
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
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
import 'package:mz_table/src/table/mz_table_semantics.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';
import 'package:mz_table/src/theme/mz_table_theme.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

/// A self-scrolling virtualized data table displaying a header, rows from
/// [delegate] laid out in [columns], and an optional [footer].
///
/// Internally wraps a single [MzSliverTable] inside a [CustomScrollView] and
/// the active [MzTableThemeData.surface], so box and sliver tables share the
/// exact same virtualization, layout, and interaction engine.
///
/// The table requires bounded horizontal constraints (and bounded vertical
/// constraints unless [shrinkWrap] is `true`). Optional capabilities—sorting,
/// filtering, selection, navigation, editing, clipboard, pinning, grouping,
/// trees, row details, and drag-and-drop—are enabled by supplying their
/// respective configuration objects; `null` leaves a feature disabled.
///
/// ```dart
/// MzTable.builder(
///   rowCount: 100,
///   rowKey: (row) => row,
///   columns: [
///     MzColumn(id: 'id', title: 'ID', text: (row) => '#$row'),
///     MzColumn(id: 'title', title: 'Title', text: (row) => 'Task $row'),
///   ],
/// )
/// ```
///
/// See also:
///
///  * [MzSliverTable], the sliver equivalent for embedding inside an existing
///    [CustomScrollView].
///  * [MzTable.builder], a convenience constructor for index-addressed rows.
///  * [MzTableTheme], which controls visual tokens and default styling.
class MzTable extends StatelessWidget {
  /// Creates an [MzTable] backed by [delegate] and displaying [columns].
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
    this.semantics,
    this.semanticsId,
    this.semanticsLabels,
  });

  /// Creates an [MzTable] with [rowCount] index-addressed data rows backed by
  /// an [MzTableBuilderDelegate].
  ///
  /// See [MzSliverTable.builder] for details on [rowKey], [indexOfRowKey],
  /// [fitRows], [treeAt], and [dataVersion].
  MzTable.builder({
    required int rowCount,
    required this.columns,
    Object? Function(int index)? rowKey,
    int? Function(Object key)? indexOfRowKey,
    Iterable<int>? Function(Object columnId)? fitRows,
    MzTreeNode? Function(int index)? treeAt,
    bool Function(int index)? isRowEnabled,
    Iterable<Object> Function(int start, int end)? hiddenRowKeys,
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
    this.semantics,
    this.semanticsId,
    this.semanticsLabels,
  }) : delegate = MzTableBuilderDelegate(
         rowCount: rowCount,
         rowKey: rowKey,
         indexOfRowKey: indexOfRowKey,
         fitRows: fitRows,
         treeAt: treeAt,
         isRowEnabled: isRowEnabled,
         hiddenRowKeys: hiddenRowKeys,
         dataVersion: dataVersion,
       );

  /// {@macro mz_table.MzSliverTable.delegate}
  final MzTableDelegate delegate;

  /// {@macro mz_table.MzSliverTable.columns}
  final List<MzColumnNode> columns;

  /// The vertical scroll configuration (direction, controller, and physics)
  /// for the table's internal [CustomScrollView].
  ///
  /// Defaults to `const ScrollableDetails.vertical()`. Asserts in debug mode
  /// that [ScrollableDetails.direction] is vertical.
  final ScrollableDetails verticalDetails;

  /// The horizontal scroll configuration (controller and physics) for the
  /// unpinned scrolling body columns.
  ///
  /// When `null`, the table creates and owns an internal horizontal
  /// [ScrollController]. Asserts in debug mode that a non-null
  /// [ScrollableDetails.direction] is horizontal (`Axis.horizontal`); the
  /// effective scroll direction follows the ambient [Directionality].
  final ScrollableDetails? horizontalDetails;

  /// {@macro mz_table.MzSliverTable.leadingAreaDetails}
  final ScrollableDetails? leadingAreaDetails;

  /// {@macro mz_table.MzSliverTable.trailingAreaDetails}
  final ScrollableDetails? trailingAreaDetails;

  /// {@macro mz_table.MzSliverTable.header}
  final MzTableHeader? header;

  /// {@macro mz_table.MzSliverTable.footer}
  final MzTableFooter? footer;

  /// {@macro mz_table.MzSliverTable.itemExtent}
  final double? itemExtent;

  /// {@macro mz_table.MzSliverTable.itemExtentBuilder}
  final MzTableItemExtentBuilder? itemExtentBuilder;

  /// {@macro mz_table.MzSliverTable.estimatedItemExtent}
  final double? estimatedItemExtent;

  /// {@macro mz_table.MzSliverTable.estimatedGroupRowExtent}
  final double? estimatedGroupRowExtent;

  /// {@macro mz_table.MzSliverTable.style}
  final MzTableStyle? style;

  /// {@macro mz_table.MzSliverTable.pinning}
  final MzTablePinning? pinning;

  /// {@macro mz_table.MzSliverTable.gestures}
  final MzTableGestures? gestures;

  /// {@macro mz_table.MzSliverTable.selection}
  final MzTableSelection? selection;

  /// {@macro mz_table.MzSliverTable.sorting}
  final MzTableSorting? sorting;

  /// {@macro mz_table.MzSliverTable.filtering}
  final MzTableFiltering? filtering;

  /// {@macro mz_table.MzSliverTable.cellMarks}
  final MzCellMarks? cellMarks;

  /// {@macro mz_table.MzSliverTable.rowSwiping}
  final MzRowSwiping? rowSwiping;

  /// {@macro mz_table.MzSliverTable.tooltips}
  final MzCellTooltips? tooltips;

  /// {@macro mz_table.MzSliverTable.mergedCells}
  final MzMergedCells? mergedCells;

  /// {@macro mz_table.MzSliverTable.emptyBuilder}
  final WidgetBuilder? emptyBuilder;

  /// {@macro mz_table.MzSliverTable.emptyHasScrollBody}
  final bool emptyHasScrollBody;

  /// {@macro mz_table.MzSliverTable.foregroundBuilder}
  final WidgetBuilder? foregroundBuilder;

  /// {@macro mz_table.MzSliverTable.performance}
  final MzTablePerformance performance;

  /// {@macro mz_table.MzSliverTable.mountOverFrames}
  final bool mountOverFrames;

  /// Whether this table is the primary vertical scroll view associated with the
  /// parent [PrimaryScrollController], matching [ScrollView.primary].
  final bool? primary;

  /// Whether the vertical scroll view shrink-wraps its content along the main
  /// axis, matching [ScrollView.shrinkWrap].
  ///
  /// Defaults to `false`.
  final bool shrinkWrap;

  /// The vertical viewport cache extent in logical pixels, or `null` to use the
  /// default viewport cache extent.
  ///
  /// When non-null, converted internally to [ScrollCacheExtent.pixels] and
  /// passed to [ScrollView.scrollCacheExtent].
  final double? cacheExtent;

  /// The clipping behavior applied to the internal [CustomScrollView], matching
  /// [ScrollView.clipBehavior].
  ///
  /// Defaults to [Clip.hardEdge].
  final Clip clipBehavior;

  /// The gesture recognition strategy determining when drag start behavior
  /// begins for vertical scrolling, matching [ScrollView.dragStartBehavior].
  ///
  /// Defaults to [DragStartBehavior.start].
  final DragStartBehavior dragStartBehavior;

  /// How vertical scrolling dismisses the on-screen keyboard, matching
  /// [ScrollView.keyboardDismissBehavior].
  final ScrollViewKeyboardDismissBehavior? keyboardDismissBehavior;

  /// Optional restoration identifier for saving and restoring vertical scroll
  /// offset, matching [ScrollView.restorationId].
  final String? restorationId;

  /// Optional [ScrollBehavior] overriding how scroll physics, overscroll
  /// indicators, and scrollbars behave for this table.
  final ScrollBehavior? scrollBehavior;

  /// The hit-test behavior of the internal [CustomScrollView], matching
  /// [ScrollView.hitTestBehavior].
  ///
  /// Defaults to [HitTestBehavior.opaque].
  final HitTestBehavior hitTestBehavior;

  /// {@macro mz_table.MzSliverTable.controller}
  final MzTableController? controller;

  /// {@macro mz_table.MzSliverTable.focusNode}
  final FocusNode? focusNode;

  /// {@macro mz_table.MzSliverTable.autofocus}
  final bool autofocus;

  /// {@macro mz_table.MzSliverTable.navigation}
  final MzTableNavigation? navigation;

  /// {@macro mz_table.MzSliverTable.clipboard}
  final MzTableClipboard? clipboard;

  /// {@macro mz_table.MzSliverTable.editing}
  final MzTableEditing? editing;

  /// {@macro mz_table.MzSliverTable.grouping}
  final MzTableGrouping? grouping;

  /// {@macro mz_table.MzSliverTable.tree}
  final MzTableTree? tree;

  /// {@macro mz_table.MzSliverTable.rowDetails}
  final MzRowDetails? rowDetails;

  /// {@macro mz_table.MzSliverTable.placeholder}
  final MzTablePlaceholder? placeholder;

  /// {@macro mz_table.MzSliverTable.contextMenuBuilder}
  final MzTableContextMenuBuilder? contextMenuBuilder;

  /// {@macro mz_table.MzSliverTable.contextMenuAnimationStyle}
  final AnimationStyle? contextMenuAnimationStyle;

  /// {@macro mz_table.MzSliverTable.columnMenu}
  final MzColumnMenu? columnMenu;

  /// {@macro mz_table.MzSliverTable.columnResizing}
  final MzColumnResizing? columnResizing;

  /// {@macro mz_table.MzSliverTable.columnReordering}
  final MzColumnReordering? columnReordering;

  /// {@macro mz_table.MzSliverTable.columnHiding}
  final MzColumnHiding? columnHiding;

  /// {@macro mz_table.MzSliverTable.rowReordering}
  final MzRowReordering? rowReordering;

  /// {@macro mz_table.MzSliverTable.semantics}
  final MzTableSemanticsResolver? semantics;

  /// {@macro mz_table.MzSliverTable.semanticsId}
  final String? semanticsId;

  /// {@macro mz_table.MzSliverTable.semanticsLabels}
  final MzTableSemanticsLabels? semanticsLabels;

  /// The default keyboard shortcut bindings for a table on
  /// [defaultTargetPlatform].
  ///
  /// Includes arrow movement (with Shift range extension and Ctrl/Cmd
  /// edge jumps), Page Up/Page Down, Home/End, Tab, Enter, Escape, Space, F2,
  /// Shift+F10 / context menu key, Delete/Backspace, and clipboard/undo
  /// command chords. Custom bindings in [MzTableNavigation.shortcuts] override
  /// these defaults.
  static Map<ShortcutActivator, Intent> get defaultShortcuts =>
      mzTableShortcutsFor(defaultTargetPlatform);

  /// Returns the default keyboard shortcut bindings for [platform].
  ///
  /// Uses Cmd modifiers on Apple platforms and Ctrl elsewhere.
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

  // Inner sliver forwarding all table-specific parameters.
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
    semantics: semantics,
    semanticsId: semanticsId,
    semanticsLabels: semanticsLabels,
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

  // Height of auto-height pinned header chrome tracked above the scrollbar.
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

  // Height of trailing pinned rows and footer cleared by scrollbars.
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

// No-op decoration painting nothing and declining hit tests.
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

// Reports a clear FlutterError when MzTable receives unbounded width or
// unbounded height (without shrinkWrap), preventing cascading viewport errors.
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
