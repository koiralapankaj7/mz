/// Virtualized 2D org chart and hierarchy renderer widget.
///
/// @docImport 'controller.dart';
/// @docImport 'layout_engine.dart';
/// @docImport 'semantics.dart';
/// @docImport 'types.dart';
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_hierarchy/src/controller.dart';
import 'package:mz_hierarchy/src/layout_engine.dart';
import 'package:mz_hierarchy/src/semantics.dart';
import 'package:mz_hierarchy/src/types.dart';
import 'package:mz_hierarchy/src/viewport.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzSemanticsAnnotation, MzSemanticsResolver;

/// A lightweight, 120 FPS virtualized 2D org chart and hierarchy renderer.
///
/// Callers pass domain objects [T] directly (via [MzHierarchyView.new] or
/// [MzHierarchyView.indexed]) together with [keyOf], [parentKeyOf], and
/// [nodeBuilder]. No wrapper objects are required.
///
/// * **Pure-Dart O(N) layout:** Computes Buchheim-Walker coordinates in
///   [MzHierarchyOrientation.topDown], [MzHierarchyOrientation.leftRight], or
///   enterprise [MzHierarchyOrientation.compact] spine mode.
/// * **True layout-phase virtualization:** Only builds and mounts node cards
///   intersecting the visible viewport + [cacheExtent]; zero `setState` on
///   pan/zoom frames.
/// * **Automatic LOD:** Below [lodThreshold], replaces mounted widget cards
///   with fast canvas rectangles during wide zoom-outs.
/// * **Keyboard & Accessibility:** Supports arrow-key tree navigation,
///   `Enter`/`Space` activation/expansion, `+`/`-`/`0` zoom/fit shortcuts,
///   RTL mirroring, and lazy [MzHierarchySemanticsResolver] integration.
class MzHierarchyView<T> extends StatefulWidget {
  /// Creates an [MzHierarchyView] from an explicit list of domain [items].
  MzHierarchyView({
    super.key,
    required List<T> items,
    required this.keyOf,
    required this.parentKeyOf,
    required this.nodeBuilder,
    this.isAssistant,
    this.secondaryParentKeysOf,
    this.nodeSize = const Size(200, 88),
    this.nodeSizeBuilder,
    this.orientation = MzHierarchyOrientation.topDown,
    this.siblingSpacing = 24,
    this.subtreeSpacing = 40,
    this.levelSpacing = 56,
    this.compactThreshold = 4,
    this.compactColumns = 2,
    this.contentPadding = const EdgeInsets.all(48),
    this.controller,
    this.minScale = 0.1,
    this.maxScale = 2.5,
    this.cacheExtent = 160,
    this.lodThreshold = 0.30,
    this.style = const MzHierarchyStyle(),
    this.lodColorBuilder,
    this.panEnabled = true,
    this.zoomEnabled = true,
    this.keyboardNavigationEnabled = true,
    this.textDirection,
    this.expandedKeys,
    this.onToggleExpand,
    this.initialExpandDepth,
    this.selectedKeys = const <String>{},
    this.focusedKey,
    this.onNodeTap,
    this.onFocusChanged,
    this.onReparent,
    this.canReparent,
    this.semantics,
    this.semanticsId,
    this.semanticLabelBuilder,
    this.focusNode,
    this.dataVersion,
  }) : assert(
         nodeSize.width > 0 && nodeSize.height > 0 && nodeSize.isFinite,
         'nodeSize must have positive, finite width and height',
       ),
       assert(
         minScale > 0 && maxScale >= minScale,
         'minScale must be > 0 and <= maxScale',
       ),
       assert(
         cacheExtent >= 0 && cacheExtent.isFinite,
         'cacheExtent must be non-negative and finite',
       ),
       assert(lodThreshold >= 0, 'lodThreshold must be non-negative'),
       assert(compactThreshold >= 1, 'compactThreshold must be at least 1'),
       assert(
         compactColumns >= 1 && compactColumns <= 2,
         'compactColumns must be 1 or 2',
       ),
       itemCount = items.length,
       itemAt = ((i) => items[i]);

  /// Creates an [MzHierarchyView] backed by zero-copy indexed accessors.
  ///
  /// Ideal for integrating with external data stores without copying items
  /// into an intermediate list. As with [MzHierarchyView.new], every rebuild
  /// asks the callbacks again and lays the chart out only if an answer
  /// changed, so a store that changed needs nothing but a rebuild.
  MzHierarchyView.indexed({
    super.key,
    required this.itemCount,
    required this.itemAt,
    required this.keyOf,
    required this.parentKeyOf,
    required this.nodeBuilder,
    this.isAssistant,
    this.secondaryParentKeysOf,
    this.nodeSize = const Size(200, 88),
    this.nodeSizeBuilder,
    this.orientation = MzHierarchyOrientation.topDown,
    this.siblingSpacing = 24,
    this.subtreeSpacing = 40,
    this.levelSpacing = 56,
    this.compactThreshold = 4,
    this.compactColumns = 2,
    this.contentPadding = const EdgeInsets.all(48),
    this.controller,
    this.minScale = 0.1,
    this.maxScale = 2.5,
    this.cacheExtent = 160,
    this.lodThreshold = 0.30,
    this.style = const MzHierarchyStyle(),
    this.lodColorBuilder,
    this.panEnabled = true,
    this.zoomEnabled = true,
    this.keyboardNavigationEnabled = true,
    this.textDirection,
    this.expandedKeys,
    this.onToggleExpand,
    this.initialExpandDepth,
    this.selectedKeys = const <String>{},
    this.focusedKey,
    this.onNodeTap,
    this.onFocusChanged,
    this.onReparent,
    this.canReparent,
    this.semantics,
    this.semanticsId,
    this.semanticLabelBuilder,
    this.focusNode,
    this.dataVersion,
  }) : assert(itemCount >= 0, 'itemCount must be non-negative'),
       assert(
         nodeSize.width > 0 && nodeSize.height > 0 && nodeSize.isFinite,
         'nodeSize must have positive, finite width and height',
       ),
       assert(
         minScale > 0 && maxScale >= minScale,
         'minScale must be > 0 and <= maxScale',
       ),
       assert(
         cacheExtent >= 0 && cacheExtent.isFinite,
         'cacheExtent must be non-negative and finite',
       ),
       assert(lodThreshold >= 0, 'lodThreshold must be non-negative'),
       assert(compactThreshold >= 1, 'compactThreshold must be at least 1'),
       assert(
         compactColumns >= 1 && compactColumns <= 2,
         'compactColumns must be 1 or 2',
       );

  /// Number of domain items.
  final int itemCount;

  /// Zero-based item accessor returning the domain item at `index`.
  final T Function(int index) itemAt;

  /// Extracts a unique string key for each domain item.
  ///
  /// Asked once for every item instance: see [dataVersion] for items that
  /// change their own key.
  final MzHierarchyKeyExtractor<T> keyOf;

  /// Extracts the optional parent key for each domain item.
  final MzHierarchyParentKeyExtractor<T> parentKeyOf;

  /// Builds the card widget for each visible node.
  final MzHierarchyNodeBuilder<T> nodeBuilder;

  /// Optional predicate marking assistant / staff nodes that branch off the
  /// parent's trunk before normal reports.
  final MzHierarchyNodePredicate<T>? isAssistant;

  /// Optional extractor returning secondary / matrix parent keys painted as
  /// dashed connectors.
  final MzHierarchySecondaryParentsExtractor<T>? secondaryParentKeysOf;

  /// Uniform fallback node size in world logical pixels.
  final Size nodeSize;

  /// Optional per-node size override.
  final MzHierarchyNodeSizeBuilder<T>? nodeSizeBuilder;

  /// Layout direction and compact packing mode.
  final MzHierarchyOrientation orientation;

  /// Minimum spacing between adjacent siblings.
  final double siblingSpacing;

  /// Minimum spacing between adjacent subtrees.
  final double subtreeSpacing;

  /// Spacing between consecutive hierarchy depth levels.
  final double levelSpacing;

  /// Minimum leaf count required to trigger vertical spine stacking in
  /// [MzHierarchyOrientation.compact] mode.
  final int compactThreshold;

  /// Number of columns in a compact vertical spine (typically 1 or 2).
  final int compactColumns;

  /// Padding applied when framing or resetting the viewport.
  final EdgeInsets contentPadding;

  /// Optional camera controller. When omitted, an internal controller is
  /// created and disposed automatically.
  final MzHierarchyController? controller;

  /// Minimum allowed zoom scale.
  final double minScale;

  /// Maximum allowed zoom scale.
  final double maxScale;

  /// Viewport cache margin in screen logical pixels for pre-mounting nearby
  /// nodes.
  final double cacheExtent;

  /// Zoom scale below which low-zoom canvas LOD rectangles replace mounted
  /// node widgets. Taps and accessibility semantics remain active via layout
  /// hit-testing and virtualized LOD semantics nodes. Set to `0` to disable
  /// LOD.
  final double lodThreshold;

  /// Visual style for connectors, LOD rectangles, and drop-target highlights.
  final MzHierarchyStyle style;

  /// Optional per-node LOD fill color callback.
  final MzHierarchyLodColorBuilder<T>? lodColorBuilder;

  /// Whether pointer drag / trackpad panning is enabled.
  final bool panEnabled;

  /// Whether pinch and Ctrl/Cmd+wheel zooming is enabled.
  final bool zoomEnabled;

  /// Whether keyboard tree navigation and zoom shortcuts are enabled.
  final bool keyboardNavigationEnabled;

  /// Optional text direction override (defaults to ambient [Directionality]).
  final TextDirection? textDirection;

  /// Controlled set of expanded node keys.
  ///
  /// When `null`, the view manages expansion internally starting from
  /// [initialExpandDepth].
  final Set<String>? expandedKeys;

  /// Intent callback invoked when a node's expand/collapse state is toggled.
  final MzHierarchyToggleExpandCallback? onToggleExpand;

  /// Initial expansion depth used in uncontrolled mode (`null` expands all
  /// nodes, `0` collapses all roots, `1` expands roots only, etc.).
  final int? initialExpandDepth;

  /// Keys of currently selected nodes.
  final Set<String> selectedKeys;

  /// Controlled focused node key. When `null`, keyboard navigation tracks focus
  /// internally.
  final String? focusedKey;

  /// Intent callback invoked when a node card is tapped or activated via
  /// `Enter`.
  final MzHierarchyNodeCallback<T>? onNodeTap;

  /// Intent callback invoked when keyboard focus moves to another node.
  final ValueChanged<String?>? onFocusChanged;

  /// Optional drag-to-reparent intent callback.
  ///
  /// When non-null, long-press-dragging a node allows dropping it onto another
  /// valid node (or empty canvas to promote to root). Self/descendant cycles
  /// are prevented automatically.
  final MzHierarchyReparentCallback? onReparent;

  /// Optional predicate restricting valid reparent targets when [onReparent]
  /// is enabled.
  final MzHierarchyCanReparentPredicate? canReparent;

  /// Optional widget-level semantics resolver merged over any ambient
  /// [MzHierarchySemantics].
  final MzHierarchySemanticsResolver? semantics;

  /// Optional scope identifier passed on resolved [MzHierarchySemanticsTarget]
  /// objects.
  final String? semanticsId;

  /// Optional accessibility label builder for node cards.
  final MzHierarchySemanticLabelBuilder<T>? semanticLabelBuilder;

  /// Optional [FocusNode] for keyboard navigation. When omitted, an internal
  /// focus node is created and disposed automatically.
  final FocusNode? focusNode;

  /// Optional version token that triggers a layout recomputation whenever its
  /// value changes.
  ///
  /// Needed only for items that change the key [keyOf] reads from them in
  /// place. Every other change is noticed when the view is rebuilt.
  final Object? dataVersion;

  @override
  State<MzHierarchyView<T>> createState() => MzHierarchyViewState<T>();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(IntProperty('itemCount', itemCount))
      ..add(EnumProperty<MzHierarchyOrientation>('orientation', orientation))
      ..add(
        DiagnosticsProperty<MzHierarchyController>(
          'controller',
          controller,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<Size>(
          'nodeSize',
          nodeSize,
          defaultValue: const Size(200, 88),
        ),
      )
      ..add(DoubleProperty('siblingSpacing', siblingSpacing, defaultValue: 24))
      ..add(DoubleProperty('subtreeSpacing', subtreeSpacing, defaultValue: 40))
      ..add(DoubleProperty('levelSpacing', levelSpacing, defaultValue: 56))
      ..add(IntProperty('compactThreshold', compactThreshold, defaultValue: 4))
      ..add(IntProperty('compactColumns', compactColumns, defaultValue: 2))
      ..add(
        DiagnosticsProperty<EdgeInsets>(
          'contentPadding',
          contentPadding,
          defaultValue: const EdgeInsets.all(48),
        ),
      )
      ..add(DoubleProperty('minScale', minScale, defaultValue: 0.1))
      ..add(DoubleProperty('maxScale', maxScale, defaultValue: 2.5))
      ..add(DoubleProperty('cacheExtent', cacheExtent, defaultValue: 160))
      ..add(DoubleProperty('lodThreshold', lodThreshold, defaultValue: 0.3))
      ..add(
        DiagnosticsProperty<MzHierarchyStyle>(
          'style',
          style,
          defaultValue: const MzHierarchyStyle(),
        ),
      )
      ..add(
        FlagProperty('panEnabled', value: panEnabled, ifFalse: 'cannot pan'),
      )
      ..add(
        FlagProperty('zoomEnabled', value: zoomEnabled, ifFalse: 'cannot zoom'),
      )
      ..add(
        FlagProperty(
          'keyboardNavigationEnabled',
          value: keyboardNavigationEnabled,
          ifFalse: 'no keyboard navigation',
        ),
      )
      ..add(
        EnumProperty<TextDirection>(
          'textDirection',
          textDirection,
          defaultValue: null,
        ),
      )
      ..add(
        IterableProperty<String>(
          'expandedKeys',
          expandedKeys,
          defaultValue: null,
        ),
      )
      ..add(
        IntProperty(
          'initialExpandDepth',
          initialExpandDepth,
          defaultValue: null,
        ),
      )
      ..add(
        IterableProperty<String>(
          'selectedKeys',
          selectedKeys,
          defaultValue: const <String>{},
        ),
      )
      ..add(StringProperty('focusedKey', focusedKey, defaultValue: null))
      ..add(StringProperty('semanticsId', semanticsId, defaultValue: null))
      ..add(
        DiagnosticsProperty<FocusNode>(
          'focusNode',
          focusNode,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<Object>(
          'dataVersion',
          dataVersion,
          defaultValue: null,
        ),
      );
  }
}

/// State for [MzHierarchyView].
class MzHierarchyViewState<T> extends State<MzHierarchyView<T>>
    with TickerProviderStateMixin {
  MzHierarchyController? _internalController;
  FocusNode? _internalFocusNode;

  MzHierarchyLayoutResult _layout = MzHierarchyLayoutResult.empty(
    const MzHierarchyLayoutConfig(),
  );
  Set<String>? _uncontrolledExpandedKeys;
  Set<String>? _uncontrolledCollapsedKeys;
  bool _uncontrolledInitialized = false;
  String? _internalFocusedKey;
  bool _needsInitialFraming = false;

  // Pan / pinch gesture state (mutates controller directly, zero setState).
  double _lastGestureScale = 1;
  Offset _lastFocalPoint = Offset.zero;

  // Stands in for the tap handling of the cards while they are painted boxes.
  late final TapGestureRecognizer _lodTap;

  // Optional drag-to-reparent state.
  String? _draggingKey;
  String? _dropTargetKey;
  bool _dropOverEmptyCanvas = false;

  TextDirection _resolvedTextDirection = TextDirection.ltr;

  MzHierarchyController get _controller =>
      widget.controller ?? _internalController!;

  FocusNode get _focusNode => widget.focusNode ?? _internalFocusNode!;

  Set<String>? get _effectiveExpandedKeys =>
      widget.expandedKeys ?? _uncontrolledExpandedKeys;

  Set<String>? get _effectiveCollapsedKeys =>
      widget.expandedKeys != null || _uncontrolledExpandedKeys != null
      ? null
      : _uncontrolledCollapsedKeys;

  String? get _effectiveFocusedKey => widget.focusedKey ?? _internalFocusedKey;

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _internalController = MzHierarchyController();
    }
    _needsInitialFraming = !_controller.hasExplicitTransform;
    if (widget.focusNode == null) {
      _internalFocusNode = FocusNode(debugLabel: 'MzHierarchyView');
    }
    _lodTap = TapGestureRecognizer(debugOwner: this)
      ..onTapUp = (details) {
        if (_lodNodeAt(details.localPosition) case final index?) {
          _activateNodeAt(index);
        }
      };
    _attachController();
    _initUncontrolledExpansionIfNeeded();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _lodTap.gestureSettings = MediaQuery.maybeGestureSettingsOf(context);
    _resolveTextDirection();
    _updateLayout();
  }

  @override
  void didUpdateWidget(MzHierarchyView<T> oldWidget) {
    super.didUpdateWidget(oldWidget);

    final controllerChanged = !identical(
      widget.controller,
      oldWidget.controller,
    );
    if (controllerChanged) {
      final oldController = oldWidget.controller ?? _internalController;
      oldController?.detach(this);
      if (widget.controller == null) {
        _internalController ??= MzHierarchyController();
      } else {
        _internalController?.dispose();
        _internalController = null;
      }
      _needsInitialFraming = !_controller.hasExplicitTransform;
      _attachController();
    } else {
      _controller.updateConfig(
        minScale: widget.minScale,
        maxScale: widget.maxScale,
        lodThreshold: widget.lodThreshold,
        contentPadding: widget.contentPadding,
      );
    }

    if (!(widget.panEnabled || widget.zoomEnabled) &&
        (oldWidget.panEnabled || oldWidget.zoomEnabled)) {
      _controller.setGestureActive(active: false, notify: false);
    }

    if (!identical(widget.focusNode, oldWidget.focusNode)) {
      if (widget.focusNode == null) {
        _internalFocusNode ??= FocusNode(debugLabel: 'MzHierarchyView');
      } else {
        _internalFocusNode?.dispose();
        _internalFocusNode = null;
      }
    }

    _resolveTextDirection();

    if (widget.expandedKeys == null &&
        (oldWidget.expandedKeys != null ||
            widget.initialExpandDepth != oldWidget.initialExpandDepth)) {
      _uncontrolledInitialized = false;
      _uncontrolledExpandedKeys = null;
      _uncontrolledCollapsedKeys = null;
      _initUncontrolledExpansionIfNeeded();
    }

    _updateLayout(
      keysMayHaveChanged: widget.dataVersion != oldWidget.dataVersion,
    );
    if (widget.controller == null &&
        (widget.orientation != oldWidget.orientation ||
            widget.textDirection != oldWidget.textDirection)) {
      _needsInitialFraming = true;
    }
    if (_internalFocusedKey != null &&
        _layout.nodeForKey(_internalFocusedKey!) == null) {
      _internalFocusedKey = null;
    }
    if (_draggingKey != null && _layout.nodeForKey(_draggingKey!) == null) {
      _draggingKey = null;
      _dropTargetKey = null;
      _dropOverEmptyCanvas = false;
    }

    if (widget.onReparent == null && _draggingKey != null) {
      _draggingKey = null;
      _dropTargetKey = null;
      _dropOverEmptyCanvas = false;
    }
  }

  @override
  void dispose() {
    final activeController = widget.controller ?? _internalController;
    activeController?.detach(this);
    _lodTap.dispose();
    _internalController?.dispose();
    _internalController = null;
    _internalFocusNode?.dispose();
    _internalFocusNode = null;
    super.dispose();
  }

  void _attachController() {
    _controller.attach(
      vsync: this,
      minScale: widget.minScale,
      maxScale: widget.maxScale,
      lodThreshold: widget.lodThreshold,
      contentPadding: widget.contentPadding,
    );
  }

  void _resolveTextDirection() {
    _resolvedTextDirection =
        widget.textDirection ??
        Directionality.maybeOf(context) ??
        TextDirection.ltr;
  }

  void _initUncontrolledExpansionIfNeeded() {
    if (widget.expandedKeys != null || _uncontrolledInitialized) return;
    _uncontrolledInitialized = true;
    final depthLimit = widget.initialExpandDepth;
    if (depthLimit == null) {
      _uncontrolledExpandedKeys = null;
      _uncontrolledCollapsedKeys = null;
      return;
    }
    _uncontrolledCollapsedKeys = null;
    if (depthLimit <= 0) {
      _uncontrolledExpandedKeys = <String>{};
      return;
    }
    // Compute full tree depths once to seed uncontrolled expanded keys.
    final full = MzHierarchyLayoutEngine.compute<T>(
      itemCount: widget.itemCount,
      itemAt: widget.itemAt,
      keyOf: widget.keyOf,
      parentKeyOf: widget.parentKeyOf,
      config: _layoutConfig(),
    );
    _uncontrolledExpandedKeys = <String>{
      for (final node in full.nodes)
        if (node.depth < depthLimit && node.hasChildren) node.key,
    };
  }

  MzHierarchyLayoutConfig _layoutConfig() {
    final w = widget.nodeSize.width;
    final h = widget.nodeSize.height;
    return MzHierarchyLayoutConfig(
      orientation: widget.orientation,
      defaultWidth: w.isFinite && w > 0 ? w : 200,
      defaultHeight: h.isFinite && h > 0 ? h : 88,
      siblingSpacing:
          widget.siblingSpacing.isFinite && widget.siblingSpacing >= 0
          ? widget.siblingSpacing
          : 24,
      subtreeSpacing:
          widget.subtreeSpacing.isFinite && widget.subtreeSpacing >= 0
          ? widget.subtreeSpacing
          : 40,
      levelSpacing: widget.levelSpacing.isFinite && widget.levelSpacing >= 0
          ? widget.levelSpacing
          : 56,
      compactThreshold: widget.compactThreshold < 1
          ? 1
          : widget.compactThreshold,
      compactColumns: widget.compactColumns.clamp(1, 2),
      rtl: _resolvedTextDirection == TextDirection.rtl,
    );
  }

  /// Asks the callbacks for the chart as it is now, and lays it out again if
  /// one of them answers differently than for the layout shown so far.
  void _updateLayout({bool keysMayHaveChanged = false, bool notify = false}) {
    final sizeBuilder = widget.nodeSizeBuilder;
    _layout = MzHierarchyLayoutEngine.compute<T>(
      previous: keysMayHaveChanged ? null : _layout,
      itemCount: widget.itemCount,
      itemAt: widget.itemAt,
      keyOf: widget.keyOf,
      parentKeyOf: widget.parentKeyOf,
      config: _layoutConfig(),
      expandedKeys: _effectiveExpandedKeys,
      collapsedKeys: _effectiveCollapsedKeys,
      isAssistant: widget.isAssistant,
      secondaryParentKeysOf: widget.secondaryParentKeysOf,
      sizeOf: sizeBuilder == null
          ? null
          : (item) {
              final s = sizeBuilder(item);
              return (s.width, s.height);
            },
    );
    _controller.updateLayout(_layout, vsync: this, notify: notify);
  }

  void _toggleExpand(String key) {
    final node = _layout.nodeForKey(key);
    if (node == null || !node.hasChildren) return;
    final nextExpanded = !node.isExpanded;

    if (widget.expandedKeys == null) {
      if (widget.initialExpandDepth == null &&
          _uncontrolledExpandedKeys == null) {
        // Expand-all uncontrolled mode uses a collapsed-keys deny-list so
        // future managers or newly-populated leaves naturally start expanded.
        final collapsed = _uncontrolledCollapsedKeys ??= <String>{};
        if (nextExpanded) {
          collapsed.remove(key);
        } else {
          collapsed.add(key);
        }
      } else {
        final currentSet = _uncontrolledExpandedKeys ??= <String>{};
        if (nextExpanded) {
          currentSet.add(key);
        } else {
          currentSet.remove(key);
        }
      }
      setState(() => _updateLayout(notify: true));
    }

    widget.onToggleExpand?.call(key, nextExpanded);
  }

  void _setFocusKey(String? key, {bool reveal = false}) {
    if (key == _effectiveFocusedKey) return;
    if (widget.focusedKey == null) {
      setState(() => _internalFocusedKey = key);
    }
    widget.onFocusChanged?.call(key);
    if (reveal && key != null) {
      _revealNodeIfNeeded(key);
    }
  }

  void _revealNodeIfNeeded(String key) {
    final rect = _controller.nodeRectOf(key);
    final vpSize = _controller.viewportSize;
    if (rect == null || vpSize.isEmpty) return;
    final topLeft = _controller.worldToViewport(rect.topLeft);
    final bottomRight = _controller.worldToViewport(rect.bottomRight);
    final screenRect = Rect.fromPoints(topLeft, bottomRight);
    final vpRect = Offset.zero & vpSize;
    if (!vpRect.contains(screenRect.topLeft) ||
        !vpRect.contains(screenRect.bottomRight)) {
      unawaited(_controller.centerOn(key));
    }
  }

  // ------------------------------------------------------------------
  // Gestures: pointer wheel zoom/pan, drag-to-pan, pinch-to-zoom.
  // ------------------------------------------------------------------

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      final keys = HardwareKeyboard.instance;
      final isZoomModifier = keys.isControlPressed || keys.isMetaPressed;

      if (isZoomModifier && widget.zoomEnabled) {
        GestureBinding.instance.pointerSignalResolver.register(event, (e) {
          final scroll = e as PointerScrollEvent;
          final factor = math.exp(-scroll.scrollDelta.dy * 0.0025);
          _controller.zoomBySmooth(factor, scroll.localPosition);
        });
      } else if (widget.panEnabled) {
        GestureBinding.instance.pointerSignalResolver.register(event, (e) {
          final scroll = e as PointerScrollEvent;
          _controller.panByInteractive(-scroll.scrollDelta);
        });
      }
    } else if (event is PointerScaleEvent && widget.zoomEnabled) {
      GestureBinding.instance.pointerSignalResolver.register(event, (e) {
        final scaleEvent = e as PointerScaleEvent;
        _controller.zoomBySmooth(scaleEvent.scale, scaleEvent.localPosition);
      });
    }
  }

  void _handleScaleStart(ScaleStartDetails details) {
    if (_draggingKey != null) return;
    _lastGestureScale = 1;
    _lastFocalPoint = details.localFocalPoint;
    _controller.setGestureActive(active: true);
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    _controller.setGestureActive(active: false);
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (_lodNodeAt(event.localPosition) != null) _lodTap.addPointer(event);
  }

  /// The node painted as a box under [localPosition], if any.
  int? _lodNodeAt(Offset localPosition) {
    if (!_controller.isLodActive) return null;
    final Offset(:dx, :dy) = _controller.viewportToWorld(localPosition);
    return _layout.queryVisibleNodes(dx, dy, dx, dy).lastOrNull;
  }

  void _activateNodeAt(int nodeIndex) {
    if (nodeIndex < 0 || nodeIndex >= _layout.nodes.length) return;
    final node = _layout.nodes[nodeIndex];
    if (widget.keyboardNavigationEnabled) {
      _focusNode.requestFocus();
    }
    _setFocusKey(node.key);
    if (widget.onNodeTap != null) {
      final item = widget.itemAt(node.itemIndex);
      widget.onNodeTap!(item, _nodeInfoFor(node));
    }
  }

  Color? _lodColorAt(int nodeIndex) {
    final builder = widget.lodColorBuilder;
    if (builder == null || nodeIndex < 0 || nodeIndex >= _layout.nodes.length) {
      return null;
    }
    final node = _layout.nodes[nodeIndex];
    final item = widget.itemAt(node.itemIndex);
    return builder(item, _nodeInfoFor(node));
  }

  String? _lodSemanticLabelAt(int nodeIndex) {
    final builder = widget.semanticLabelBuilder;
    if (builder == null || nodeIndex < 0 || nodeIndex >= _layout.nodes.length) {
      return null;
    }
    final node = _layout.nodes[nodeIndex];
    final item = widget.itemAt(node.itemIndex);
    return builder(item, _nodeInfoFor(node));
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    if (_draggingKey != null) return;
    final focal = details.localFocalPoint;
    final delta = widget.panEnabled ? focal - _lastFocalPoint : Offset.zero;
    _lastFocalPoint = focal;

    final rawScale = details.scale;
    final scaleRatio =
        widget.zoomEnabled &&
            rawScale.isFinite &&
            rawScale > 0 &&
            _lastGestureScale > 0
        ? rawScale / _lastGestureScale
        : 1.0;
    if (rawScale.isFinite && rawScale > 0) {
      _lastGestureScale = rawScale;
    }

    if ((scaleRatio - 1.0).abs() > 1e-6) {
      _controller.panAndZoomAt(
        panDelta: delta,
        targetScale: _controller.zoomScale * scaleRatio,
        focalViewportPoint: focal,
      );
    } else if (delta != Offset.zero) {
      _controller.panBy(delta);
    }
  }

  // ------------------------------------------------------------------
  // Optional drag-to-reparent intent (long-press drag on a node card).
  // ------------------------------------------------------------------

  void _handleReparentStart(String key) {
    if (widget.onReparent == null) return;
    setState(() {
      _draggingKey = key;
      _dropTargetKey = null;
      _dropOverEmptyCanvas = false;
    });
  }

  void _handleReparentUpdate(String key, Offset globalPosition) {
    if (_draggingKey != key || widget.onReparent == null) return;
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return;
    final localPos = renderBox.globalToLocal(globalPosition);
    final worldPos = _controller.viewportToWorld(localPos);

    String? nextTarget;
    final hits = _layout.queryVisibleNodes(
      worldPos.dx,
      worldPos.dy,
      worldPos.dx,
      worldPos.dy,
    );
    final overEmptyCanvas = hits.isEmpty;
    for (var i = hits.length - 1; i >= 0; i--) {
      final candidate = _layout.nodes[hits[i]];
      if (_isValidReparentTarget(key, candidate.key)) {
        nextTarget = candidate.key;
        break;
      }
    }
    _dropOverEmptyCanvas = overEmptyCanvas;
    if (nextTarget != _dropTargetKey) {
      setState(() => _dropTargetKey = nextTarget);
    }
  }

  void _handleReparentEnd(String key) {
    if (_draggingKey != key) return;
    final target = _dropTargetKey;
    final overEmptyCanvas = _dropOverEmptyCanvas;
    setState(() {
      _draggingKey = null;
      _dropTargetKey = null;
      _dropOverEmptyCanvas = false;
    });
    if (target != null && _isValidReparentTarget(key, target)) {
      widget.onReparent?.call(key, target);
    } else if (target == null && overEmptyCanvas) {
      final dragged = _layout.nodeForKey(key);
      if (dragged != null &&
          dragged.parentKey != null &&
          (widget.canReparent?.call(key, null) ?? true)) {
        widget.onReparent?.call(key, null);
      }
    }
  }

  void _handleReparentCancel() {
    if (_draggingKey == null && _dropTargetKey == null) return;
    setState(() {
      _draggingKey = null;
      _dropTargetKey = null;
      _dropOverEmptyCanvas = false;
    });
  }

  bool _isValidReparentTarget(String draggedKey, String targetKey) {
    if (draggedKey == targetKey) return false;
    final dragged = _layout.nodeForKey(draggedKey);
    if (dragged == null || dragged.parentKey == targetKey) return false;
    if (_layout.isSameOrDescendant(draggedKey, targetKey)) return false;
    return widget.canReparent?.call(draggedKey, targetKey) ?? true;
  }

  // ------------------------------------------------------------------
  // Keyboard navigation & zoom shortcuts.
  // ------------------------------------------------------------------

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (!widget.keyboardNavigationEnabled) return KeyEventResult.ignored;
    // Never steal keystrokes from a focused descendant (e.g. a TextField or
    // interactive button inside a node card).
    if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;

    // Zoom shortcuts: +, =, -, 0.
    if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.add ||
        key == LogicalKeyboardKey.numpadAdd) {
      if (widget.zoomEnabled) {
        unawaited(_controller.zoomTo(_controller.targetZoomScale * 1.2));
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      if (widget.zoomEnabled) {
        unawaited(_controller.zoomTo(_controller.targetZoomScale / 1.2));
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) {
      if (widget.zoomEnabled) {
        unawaited(_controller.fitToScreen());
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (_layout.isEmpty) return KeyEventResult.ignored;

    final current = _effectiveFocusedKey;
    final isHorizontal = widget.orientation == MzHierarchyOrientation.leftRight;
    final isRtl = _resolvedTextDirection == TextDirection.rtl;

    final isArrow =
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight;

    if (isArrow) {
      if (current == null || _layout.nodeForKey(current) == null) {
        if (_layout.rootIndices.isNotEmpty) {
          _setFocusKey(
            _layout.nodes[_layout.rootIndices.first].key,
            reveal: true,
          );
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      }

      final String? next;
      if (isHorizontal) {
        if (key == LogicalKeyboardKey.arrowUp) {
          next = _layout.previousSiblingOf(current);
        } else if (key == LogicalKeyboardKey.arrowDown) {
          next = _layout.nextSiblingOf(current);
        } else if (key == LogicalKeyboardKey.arrowLeft) {
          next = isRtl
              ? _layout.firstChildOf(current)
              : _layout.parentOf(current);
        } else {
          next = isRtl
              ? _layout.parentOf(current)
              : _layout.firstChildOf(current);
        }
      } else {
        if (key == LogicalKeyboardKey.arrowUp) {
          next = _layout.parentOf(current);
        } else if (key == LogicalKeyboardKey.arrowDown) {
          next = _layout.firstChildOf(current);
        } else if (key == LogicalKeyboardKey.arrowLeft) {
          next = _layout.previousSiblingOf(current);
        } else {
          next = _layout.nextSiblingOf(current);
        }
      }

      if (next != null) {
        _setFocusKey(next, reveal: true);
      }
      return KeyEventResult.handled;
    }

    if (current != null) {
      final layoutNode = _layout.nodeForKey(current);
      if (layoutNode != null) {
        if (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) {
          final item = widget.itemAt(layoutNode.itemIndex);
          final info = _nodeInfoFor(layoutNode);
          if (widget.onNodeTap != null) {
            widget.onNodeTap!(item, info);
          } else if (layoutNode.hasChildren) {
            _toggleExpand(layoutNode.key);
          }
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.space) {
          if (layoutNode.hasChildren) {
            _toggleExpand(layoutNode.key);
          } else if (widget.onNodeTap != null) {
            final item = widget.itemAt(layoutNode.itemIndex);
            widget.onNodeTap!(item, _nodeInfoFor(layoutNode));
          }
          return KeyEventResult.handled;
        }
      }
    }

    return KeyEventResult.ignored;
  }

  MzHierarchyNodeInfo _nodeInfoFor(MzHierarchyLayoutNode node) =>
      MzHierarchyNodeInfo(
        key: node.key,
        parentKey: node.parentKey,
        depth: node.depth,
        childCount: node.childCount,
        descendantCount: node.descendantCount,
        isExpanded: node.isExpanded,
        isSelected: widget.selectedKeys.contains(node.key),
        isFocused: _effectiveFocusedKey == node.key,
        isAssistant: node.isAssistant,
        isDropTarget: _dropTargetKey == node.key,
        size: Size(node.width, node.height),
        onToggleExpand: node.hasChildren ? () => _toggleExpand(node.key) : null,
      );

  Widget _buildNodeWidget(
    BuildContext context,
    int nodeIndex,
    MzHierarchySemanticsResolver? effectiveResolver,
    String? effectiveScopeId,
  ) {
    final node = _layout.nodes[nodeIndex];
    final item = widget.itemAt(node.itemIndex);
    final info = _nodeInfoFor(node);

    void handleTap() {
      if (widget.keyboardNavigationEnabled) {
        _focusNode.requestFocus();
      }
      _setFocusKey(node.key);
      widget.onNodeTap?.call(item, info);
    }

    var card = widget.nodeBuilder(context, item, info);

    // Wrap with tap & optional long-press reparent gesture handling.
    if (widget.onNodeTap != null ||
        widget.onReparent != null ||
        widget.keyboardNavigationEnabled) {
      card = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: handleTap,
        onLongPressStart: widget.onReparent == null
            ? null
            : (_) => _handleReparentStart(node.key),
        onLongPressMoveUpdate: widget.onReparent == null
            ? null
            : (d) => _handleReparentUpdate(node.key, d.globalPosition),
        onLongPressEnd: widget.onReparent == null
            ? null
            : (_) => _handleReparentEnd(node.key),
        onLongPressCancel: widget.onReparent == null
            ? null
            : _handleReparentCancel,
        child: card,
      );
    }

    // Merge built-in node semantics and optional MzSemanticsResolver overlay
    // onto a single semantic boundary node, wrapped in a RepaintBoundary so
    // mounting/unmounting nearby cards never repaints existing visible cards.
    final customLabel = widget.semanticLabelBuilder?.call(item, info);
    return RepaintBoundary(
      key: ValueKey<String>(node.key),
      child: MzSemanticsAnnotation<MzHierarchySemanticsTarget>(
        resolver: effectiveResolver,
        target: MzHierarchyNodeTarget(
          scopeId: effectiveScopeId,
          nodeKey: node.key,
          depth: node.depth,
          isSelected: info.isSelected,
          isExpanded: info.isExpanded,
          hasChildren: info.hasChildren,
          isAssistant: info.isAssistant,
        ),
        textDirection: _resolvedTextDirection,
        baseSignature: (
          customLabel,
          info.isSelected,
          info.isFocused,
          info.hasChildren,
          info.isExpanded,
          widget.onNodeTap != null,
        ),
        describeBase: (config) {
          config
            ..isSemanticBoundary = true
            ..isSelected = info.isSelected
            ..isFocused = info.isFocused
            ..textDirection = _resolvedTextDirection;
          if (info.hasChildren) {
            config.isExpanded = info.isExpanded;
          }
          if (customLabel != null) {
            config.label = customLabel;
          }
          if (widget.onNodeTap != null) {
            config.onTap = handleTap;
          }
        },
        child: card,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ambientResolver = MzHierarchySemantics.maybeOf(context);
    final ambientScope = MzHierarchySemantics.scopeIdOf(context);
    final effectiveResolver = MzSemanticsResolver.merge(
      ambientResolver,
      widget.semantics,
    );
    final effectiveScopeId = widget.semanticsId ?? ambientScope;

    final canTapLod =
        widget.lodThreshold > 0 &&
        (widget.onNodeTap != null || widget.keyboardNavigationEnabled);

    final viewport = MzHierarchyViewport(
      layout: _layout,
      controller: _controller,
      vsync: this,
      style: widget.style,
      cacheExtent: widget.cacheExtent,
      lodThreshold: widget.lodThreshold,
      selectedKeys: widget.selectedKeys,
      focusedKey: _effectiveFocusedKey,
      dropTargetKey: _dropTargetKey,
      textDirection: _resolvedTextDirection,
      needsInitialFraming: _needsInitialFraming,
      contentPadding: widget.contentPadding,
      onInitialFramed: () => _needsInitialFraming = false,
      lodColorAt: widget.lodColorBuilder == null ? null : _lodColorAt,
      lodSemanticLabelAt: widget.semanticLabelBuilder == null
          ? null
          : _lodSemanticLabelAt,
      onLodNodeTap: widget.onNodeTap == null ? null : _activateNodeAt,
      semanticsResolver: effectiveResolver,
      semanticsScopeId: effectiveScopeId,
      buildNode: (ctx, idx) =>
          _buildNodeWidget(ctx, idx, effectiveResolver, effectiveScopeId),
    );

    Widget result = viewport;
    if (widget.panEnabled || widget.zoomEnabled) {
      result = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onScaleStart: _handleScaleStart,
        onScaleUpdate: _handleScaleUpdate,
        onScaleEnd: _handleScaleEnd,
        child: result,
      );
    }
    result = Listener(
      onPointerSignal: _handlePointerSignal,
      onPointerDown: canTapLod ? _handlePointerDown : null,
      child: result,
    );

    result = Focus(
      focusNode: _focusNode,
      canRequestFocus: widget.keyboardNavigationEnabled,
      onKeyEvent: _handleKeyEvent,
      child: result,
    );

    if (effectiveResolver != null && !effectiveResolver.isDisabled) {
      return MzHierarchySemantics(
        resolver: effectiveResolver,
        scopeId: effectiveScopeId,
        child: result,
      );
    }
    if (effectiveScopeId != null) {
      return MzHierarchySemantics(
        resolver: MzSemanticsResolver.disabled,
        scopeId: effectiveScopeId,
        child: result,
      );
    }
    return result;
  }
}
