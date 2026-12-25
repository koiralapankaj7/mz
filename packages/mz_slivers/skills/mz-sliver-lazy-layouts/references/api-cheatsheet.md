# API Cheatsheet (`package:mz_slivers/mz_slivers.dart`)

Complete alphabetized surface for all **86 exported symbols** of
`package:mz_slivers/mz_slivers.dart` (exact constructors, parameters, defaults,
methods, enums, typedefs, and debug hooks).

Topic guides:

- [`layouts-and-delegates.md`](layouts-and-delegates.md) — `MzSliver`, delegates, layouts, dividers, `MzSliverState`
- [`pinning-and-sections.md`](pinning-and-sections.md) — item kinds, groups, pinning, section decorations & spacing
- [`reorder.md`](reorder.md) — drag handles, `MzReorderConfig`, drop indicators, tree drop-into, semantics
- [`performance-and-focus.md`](performance-and-focus.md) — large lists, pacing, reuse, easing, focus, counters

---

## Core Widget & State

### `MzSliver` (`StatefulWidget`)

- `MzSliver({Key? key, required MzSliverChildDelegate delegate, MzSliverLayout layout = const MzListLayout(), bool addRepaintBoundaries = true, bool addAutomaticKeepAlives = true, bool addSemanticIndexes = true, bool addTickerModes = false, int semanticIndexOffset = 0, int? Function(Widget, int)? semanticIndexCallback, MzSliverFocus focus = const MzSliverFocus(), MzSliverPinning pinning = const MzSliverPinning(), bool scrollAnchoring = false, AnimationStyle? layoutTransition, MzSectionDecoration? sectionDecoration, MzSectionSpacing? sectionSpacing, MzTreeGuides? treeGuides, MzSliverSkeleton? skeleton, MzReorderConfig? reorder, MzMountPacing? pacing, MzSliverItemReuse? itemReuse, MzExtentEasing? extentEasing})`
- `MzSliver.builder({Key? key, required int itemCount, required Widget Function(BuildContext, int) itemBuilder, MzSliverItemKind Function(int)? itemKindBuilder, double? itemExtent, double? Function(int)? itemExtentBuilder, MzSliverItemRuns? itemRuns, Iterable<int> measuredItems = const [], MzTreeItemInfo? Function(int)? treeInfoBuilder, int? Function(Key)? findChildIndexCallback, Object? Function(int)? revisionBuilder, Object? dataVersion, ...same layout/option params as default constructor})`
- `MzSliver.list({Key? key, required List<Widget> children, ...same layout/option params as default constructor})`
- Static lookups (work inside row subtrees and lifted drag overlay proxies):
  - `static MzSliverState of(BuildContext context)`
  - `static MzSliverState? maybeOf(BuildContext context)`
  - `static int? indexOf(BuildContext context)`

### `MzSliverState` (`State<MzSliver> with TickerProviderStateMixin<MzSliver>`)

- Scroll & visibility:
  - `({int first, int last})? visibleRange({bool whole = false, bool underPinned = false})`
  - `Future<void> revealIndex(int index, {Duration duration = Duration.zero, Curve curve = Curves.ease, double? alignment, double? maxAnimatedViewports})`
  - `Future<List<int>>? revealPage(int index, {required bool forward})`
  - `Future<void> ensureVisible(BuildContext context, {Duration duration = Duration.zero, Curve curve = Curves.ease, double? alignment, double? maxAnimatedViewports})`
- Reorder control & live drag telemetry:
  - `void moveItem(int from, int to)`
  - `void moveSection(int header, int to)`
  - `void cancelReorder()`
  - `void startDragRequest({required int index, required PointerDownEvent event, required MultiDragGestureRecognizer recognizer})`
  - Getters: `bool isDragging`, `int? sourceIndex`, `List<int>? dragIndices`, `int? insertIndex`, `MzReorderTarget? currentTarget`, `MzReorderDrop? currentDrop`, `Size? sourceItemSize`, `Offset? proxyOrigin`, `Axis? scrollDirection`, `bool? reverse`, `MzReorderConfig? reorderConfig`

### `MzReorderableItemInfo`

- `const MzReorderableItemInfo({required int index, required MzSliverItemKind kind})`
- Static lookups (live in row subtrees and overlay drag proxies):
  - `static MzReorderableItemInfo of(BuildContext context)`
  - `static MzReorderableItemInfo? maybeOf(BuildContext context)`
- Fields: `int index`, `MzSliverItemKind kind`

---

## Data, Delegates & Grouping

### `MzItemExtentBuilder` (`typedef`)

- `typedef MzItemExtentBuilder = double? Function(int index)`

### `MzItemKindBuilder` (`typedef`)

- `typedef MzItemKindBuilder = MzSliverItemKind Function(int index)`

### `MzSliverChildDelegate` (`abstract class`)

- `const MzSliverChildDelegate()`
- Required overrides: `int get childCount`, `Widget build(BuildContext context, int index)`
- Optional overrides: `MzSliverItemKind kindOf(int index)`, `double? get itemExtent`, `double? extentOf(int index)`, `MzSliverItemRuns? get itemRuns`, `Iterable<int> get measuredItems`, `MzTreeItemInfo? treeInfoOf(int index)`, `bool get uniformItems`, `int? Function(Key)? get findChildIndexCallback`, `int? findIndexByKey(Key key)`, `Object? revisionOf(int index)`, `Object? get dataVersion`, `bool structureChanged(MzSliverChildDelegate oldDelegate)`

### `MzSliverChildBuilderDelegate` (`extends MzSliverChildDelegate`)

- `const MzSliverChildBuilderDelegate({required Widget Function(BuildContext, int) builder, required int childCount, MzSliverItemKind Function(int)? itemKindBuilder, double? itemExtent, double? Function(int)? itemExtentBuilder, MzSliverItemRuns? itemRuns, Iterable<int> measuredItems = const [], MzTreeItemInfo? Function(int)? treeInfoBuilder, int? Function(Key)? findChildIndexCallback, Object? Function(int)? revisionBuilder, Object? dataVersion})`

### `MzSliverChildListDelegate` (`extends MzSliverChildDelegate`)

- `MzSliverChildListDelegate(List<Widget> children)` — flattens `MzSliverGroup`, `MzSliverHeader`, and `MzSliverFooter` automatically.

### `MzSliverItemRuns` (`class`)

- `MzSliverItemRuns.build(void Function(MzItemRunAdder add) build)`
- `typedef MzItemRunAdder = void Function(int count, {MzSliverItemKind kind, double? extent})`
- Properties: `int get itemCount`; methods: `MzSliverItemKind kindAt(int index)`, `double? extentAt(int index)`

### `MzSliverItemKind` (`final class`)

- `static const MzSliverItemKind item`
- `const MzSliverItemKind.itemAt(int level)`
- `const MzSliverItemKind.header({required int level, bool pinned = true})`
- `const MzSliverItemKind.footer({required int level, bool pinned = true})`
- Getters: `bool isItem`, `bool isHeader`, `bool isFooter`, `bool pinned`, `int? level`

### `MzSliverGroup` (`StatelessWidget`)

- `const MzSliverGroup({Key? key, required MzSliverHeader header, MzSliverFooter? footer, required List<Widget> children})`

### `MzSliverHeader` (`StatelessWidget`)

- `const MzSliverHeader({Key? key, bool pinned = true, required Widget child})`

### `MzSliverFooter` (`StatelessWidget`)

- `const MzSliverFooter({Key? key, bool pinned = true, required Widget child})`

---

## Layout Strategies & Custom Layout Interfaces

### `MzSliverLayout` (`abstract class`)

- `const MzSliverLayout({EdgeInsetsGeometry padding = EdgeInsets.zero})`
- Capabilities/metadata getters: `EdgeInsetsGeometry padding`, `double? itemExtent`, `double? estimatedItemExtent`, `double? estimatedHeaderExtent`, `bool itemsHaveRigidMainExtent`, `bool itemsHaveUniformCrossAxis`, `bool offsetsMonotonic`, `bool previewsReorder`, `bool reflowsOnReorder`, `bool supportsTwoAxisReorder`
- Methods: `double computeLayout({required SliverConstraints constraints, required TextDirection textDirection, required int itemCount, required MzItemExtentSource items, required MzItemLayoutSink sink})`, `void applyExtentChanges(...)`, `void layoutReorderPreview(...)`, `void paint(MzSliverPaintContext context)`, `bool shouldRelayout(covariant MzSliverLayout oldLayout)`, `bool shouldRepaint(covariant MzSliverLayout oldLayout)`

### `MzListLayout` (`final class extends MzSliverLayout`)

- `const MzListLayout({double spacing = 0, EdgeInsetsGeometry padding = EdgeInsets.zero, MzSliverDivider? divider, double? itemExtent, double? estimatedItemExtent, double? estimatedHeaderExtent})`

### `MzSliverDivider`

- `const MzSliverDivider({required Color color, double thickness = 1, double indent = 0, double endIndent = 0})`
- Methods: `copyWith(...)`, `static MzSliverDivider? lerp(MzSliverDivider? a, MzSliverDivider? b, double t)`

### `MzGridLayout` (`final class extends MzSliverLayout`)

- `const MzGridLayout({required SliverGridDelegate gridDelegate, EdgeInsetsGeometry padding = EdgeInsets.zero, double? estimatedItemExtent, double? estimatedHeaderExtent})`
- `MzGridLayout.count({required int crossAxisCount, double mainAxisSpacing = 0, double crossAxisSpacing = 0, double childAspectRatio = 1, double? mainAxisExtent, EdgeInsetsGeometry padding = EdgeInsets.zero, double? estimatedItemExtent, double? estimatedHeaderExtent})`
- `MzGridLayout.extent({required double maxCrossAxisExtent, double mainAxisSpacing = 0, double crossAxisSpacing = 0, double childAspectRatio = 1, double? mainAxisExtent, EdgeInsetsGeometry padding = EdgeInsets.zero, double? estimatedItemExtent, double? estimatedHeaderExtent})`

### `MzMasonryLayout` (`final class extends MzSliverLayout`)

- `const MzMasonryLayout({required MzMasonryGridDelegate gridDelegate, double mainAxisSpacing = 0, double crossAxisSpacing = 0, double estimatedItemExtent = 100, double? estimatedHeaderExtent, EdgeInsetsGeometry padding = EdgeInsets.zero})`
- `MzMasonryLayout.count({required int crossAxisCount, double mainAxisSpacing = 0, double crossAxisSpacing = 0, double estimatedItemExtent = 100, double? estimatedHeaderExtent, EdgeInsetsGeometry padding = EdgeInsets.zero})`
- `MzMasonryLayout.extent({required double maxCrossAxisExtent, double mainAxisSpacing = 0, double crossAxisSpacing = 0, double estimatedItemExtent = 100, double? estimatedHeaderExtent, EdgeInsetsGeometry padding = EdgeInsets.zero})`

### `MzMasonryGridDelegate` (`abstract class`)

- `const MzMasonryGridDelegate()`
- Methods: `int getCrossAxisCount(SliverConstraints constraints, double crossAxisSpacing)`, `bool shouldRelayout(covariant MzMasonryGridDelegate oldDelegate)`

### `MzMasonryGridDelegateWithFixedCrossAxisCount` (`extends MzMasonryGridDelegate`)

- `const MzMasonryGridDelegateWithFixedCrossAxisCount({required int crossAxisCount})`

### `MzMasonryGridDelegateWithMaxCrossAxisExtent` (`extends MzMasonryGridDelegate`)

- `const MzMasonryGridDelegateWithMaxCrossAxisExtent({required double maxCrossAxisExtent})`

### `MzItemExtentSource` (`abstract class`)

- Methods: `double extentOf(int index)`, `MzSliverItemKind kindOf(int index)`, `double spaceBefore(int index)`

### `MzItemLayoutSink` (`abstract final class`)

- Buffers: `Float64List naturalOffsets`, `Float64List extents`, `Float64List crossOffsets`, `Float64List crossExtents`, `double totalExtent` (get/set), `void ensureSized(int itemCount)`

### `MzSliverPaintContext` (`abstract interface class`)

- Getters: `Canvas canvas`, `SliverConstraints constraints`, `int itemCount`, `List<int> paintedItems`
- Methods: `double paintedEndOf(int index)`, `bool pinsAt(int index)`, `void fillSpan(double start, double end, double crossStart, double crossEnd, Color color)`

---

## Pinning, Section Styling & Skeletons

### `MzPinRelease` (`enum`)

- Values: `MzPinRelease.atEnd`, `MzPinRelease.slide`

### `MzSliverPinning` (`with Diagnosticable`)

- `const MzSliverPinning({MzPinRelease release = MzPinRelease.atEnd, bool clipRows = true})`
- Method: `copyWith(...)`

### `MzSectionInfo`

- `const MzSectionInfo({required int headerIndex, required int depth, required int itemCount, required bool isInnermost})`

### `MzSectionDecoration` (`with Diagnosticable`)

- `const MzSectionDecoration({required Decoration decoration, EdgeInsetsGeometry margin = EdgeInsets.zero, bool includeHeader = true, bool includeFooter = true, bool followsDrag = true, bool followsPin = false, bool borderOnTop = true, Clip? clipBehavior})`
- `const MzSectionDecoration.builder(MzSectionDecorationResolver resolver)`
- Methods: `MzSectionDecoration? resolve(MzSectionInfo section)`, `copyWith(...)`, `static MzSectionDecoration? lerp(MzSectionDecoration? a, MzSectionDecoration? b, double t)`

### `MzSectionDecorationResolver` (`typedef`)

- `typedef MzSectionDecorationResolver = MzSectionDecoration? Function(MzSectionInfo section)`

### `MzSectionSpacing` (`with Diagnosticable`)

- `const MzSectionSpacing({double before = 0, double afterHeader = 0, double beforeFooter = 0, double after = 0})`
- `const MzSectionSpacing.around(double value)`
- `const MzSectionSpacing.builder(MzSectionSpacingResolver resolver)`
- Getters/methods: `bool isEmpty`, `MzSectionSpacing? resolve(MzSectionInfo section)`, `copyWith(...)`, `static MzSectionSpacing? lerp(MzSectionSpacing? a, MzSectionSpacing? b, double t)`

### `MzSectionSpacingResolver` (`typedef`)

- `typedef MzSectionSpacingResolver = MzSectionSpacing? Function(MzSectionInfo section)`

### `MzSliverSkeleton` (`with Diagnosticable`)

- `const MzSliverSkeleton({Color color = const Color(0x14000000), EdgeInsetsGeometry padding = const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 10), Radius radius = const Radius.circular(4), int lines = 2, double lineExtent = 10})`
- Method: `copyWith(...)`

---

## Reorder Pipeline

### `MzReorderConfig` (`with Diagnosticable`)

- `const MzReorderConfig({bool enabled = true, MzReorderDropCallback? onReorder, void Function(int)? onReorderStart, MzReorderDropCallback? onReorderUpdate, MzReorderEndCallback? onReorderEnd, MzReorderDragPredicate? canDrag, MzReorderDropPredicate? canDropTo, MzReorderMovePredicate? canMoveTo, bool allowDropInto = false, void Function(int)? onDropIntoHover, MzReorderRangeResolver? rangeOf, MzReorderDragSetResolver? dragSetOf, bool headerDragMovesSection = true, bool? longPressEnabled, Widget Function(Widget, int, Animation<double>)? proxyDecorator, MzDragSourceMode dragSourceMode = MzDragSourceMode.hidden, double dragSourceOpacity = 0.4, MzDropIndicator? dropIndicator, MzSectionDropIndicatorResolver? sectionDropIndicator, DragBoundaryDelegate<Rect>? Function(BuildContext)? dragBoundaryProvider, MzReorderSemanticAnnouncer? semanticAnnouncementBuilder, bool semanticActionsOnChild = false, MzReorderMotion motion = const MzReorderMotion()})`
- Methods: `copyWith(...)`, `static String? englishAnnouncements(MzReorderSemanticEvent event, int sourceIndex, int? destinationIndex)`

### `MzReorderMotion` (`with Diagnosticable`)

- `const MzReorderMotion({bool displaceDuringDrag = true, Duration pickupAnimationDuration = const Duration(milliseconds: 250), Duration displaceAnimationDuration = const Duration(milliseconds: 200), Duration dropIntoHoverDuration = const Duration(milliseconds: 500), double autoScrollerVelocityScalar = 50})`
- Method: `copyWith(...)`

### `MzDragHandle` (`StatefulWidget`)

- `const MzDragHandle({Key? key, required Widget child, MouseCursor? cursor, bool enabled = true, Set<PointerDeviceKind>? supportedDevices})`
- `const MzDragHandle.longPress({Key? key, required Widget child, MouseCursor? cursor, bool enabled = true, Set<PointerDeviceKind>? supportedDevices})`

### `MzItemPickup` (`enum`)

- Values: `MzItemPickup.longPress` (once the item was held for a moment), `MzItemPickup.drag` (as soon as the pointer moves)
- Returned by `MzReorderableItemInfo.pickupOf`

### `MzOverlayDragHandle` (`StatelessWidget`)

- `const MzOverlayDragHandle({Key? key, required Widget child, required Widget handle, double start = 0, MouseCursor? cursor, bool enabled = true})`

### `MzProxyDecorators` (`abstract final class`)

- `static Widget elevated(Widget child, int index, Animation<double> animation)`
- `static Widget Function(Widget, int, Animation<double>) elevatedWith({double elevation = 6, BorderRadiusGeometry? borderRadius, ShapeBorder? shape, Color? color, Color shadowColor = const Color(0x8A000000), Clip clipBehavior = Clip.none})`
- `static Widget original(Widget child, int index, Animation<double> animation)`
- `static Widget transparent(Widget child, int index, Animation<double> animation)`

### `MzDragSourceMode` (`enum`)

- Values: `MzDragSourceMode.hidden`, `MzDragSourceMode.ghost`, `MzDragSourceMode.original`

### `MzDropEdge` (`enum`)

- Values: `MzDropEdge.before`, `MzDropEdge.after`, `MzDropEdge.onto`

### `MzDropIndicator` (`abstract class`)

- `const MzDropIndicator()`
- Methods: `void paint(Canvas canvas, Rect itemRect, MzDropEdge edge, AxisDirection axisDirection)`, `void paintAligned(Canvas canvas, Rect itemRect, MzDropEdge edge, AxisDirection axisDirection, double devicePixelRatio)`

### `MzLineDropIndicator` (`extends MzDropIndicator`)

- `const MzLineDropIndicator({Color color = const Color(0xFF1565C0), double thickness = 2})`

### `MzHighlightDropIndicator` (`extends MzDropIndicator`)

- `const MzHighlightDropIndicator({Color color = const Color(0x331565C0)})`

### `MzSectionDropArea` (`enum`)

- Values: `MzSectionDropArea.section`, `MzSectionDropArea.decoration`

### `MzSectionDropIndicator` (`extends MzDropIndicator`)

- `const MzSectionDropIndicator({Color color = const Color(0x141565C0), Color? borderColor = const Color(0xFF1565C0), double borderWidth = 1.5, double radius = 6, double inset = 1, MzSectionDropArea area = MzSectionDropArea.section})`
- Method: `void paintSection(Canvas canvas, Rect rect, {BorderRadius? borderRadius})`

### `MzReorderTarget`

- `const MzReorderTarget({required int targetIndex, required MzDropEdge edge})`

### `MzReorderDrop`

- `const MzReorderDrop({required int fromIndex, required List<int> indices, required int insertIndex, required int toIndex, required MzDropEdge edge, int? intoIndex, int? beforeIndex, int? afterIndex, int? sectionIndex})`
- Getters: `int fromIndex`, `List<int> indices`, `int count`, `int insertIndex`, `int toIndex`, `MzDropEdge edge`, `bool isInto`, `bool isNoOp`, `int? intoIndex`, `int? beforeIndex`, `int? afterIndex`, `int? sectionIndex`

### `MzReorderEnd`

- `const MzReorderEnd({required int fromIndex, MzReorderDrop? drop, bool cancelled = false})`
- Getters: `int fromIndex`, `MzReorderDrop? drop`, `bool cancelled`, `bool dropped`

### `MzIndexRange` (`final class extends ListBase<int>`)

- `MzIndexRange(int start, int length)` — zero-allocation lazy contiguous range `[start, start + length)`.

### `MzReorderSemanticActions` (`abstract final class`)

- `static ValueListenable<Map<CustomSemanticsAction, void Function()>>? maybeOf(BuildContext context)`

### `MzEscapeHandler` (`final class`)

- `MzEscapeHandler(ValueGetter<bool> onEscape)`: hears `Escape` before the focused widget does, for something under way that has no focus of its own
- Methods: `void start()`, `void stop()`

### `MzMenuFocus` (`StatelessWidget`)

- `const MzMenuFocus({required Widget child, Key? key, FocusScopeNode? node, bool autofocus = true})`: around the content of a menu, takes the keyboard focus as it opens, moves it by the arrow keys on every platform, and gives it back as the menu closes

### `MzReorderSemanticEvent` (`enum`)

- Values: `MzReorderSemanticEvent.pickup`, `MzReorderSemanticEvent.move`, `MzReorderSemanticEvent.drop`, `MzReorderSemanticEvent.cancel`

### Reorder Callback Typedefs (9)

- `MzReorderDragPredicate = bool Function(int index)`
- `MzReorderDragSetResolver = List<int> Function(int index)`
- `MzReorderDropCallback = void Function(MzReorderDrop drop)`
- `MzReorderDropPredicate = bool Function(MzReorderDrop drop)`
- `MzReorderEndCallback = void Function(MzReorderEnd end)`
- `MzReorderMovePredicate = bool Function(int fromIndex, int toIndex)`
- `MzReorderRangeResolver = (int, int)? Function(int index)`
- `MzReorderSemanticAnnouncer = String? Function(MzReorderSemanticEvent event, int sourceIndex, int? destinationIndex)`
- `MzSectionDropIndicatorResolver = MzDropIndicator? Function(MzSectionInfo section)`

---

## Performance, Pacing, Focus & Diagnostics

### `MzMountPacing` (`with Diagnosticable`)

- `const MzMountPacing({int? chunkedMountBudget, Duration? mountTimeBudget, bool progressiveMounting = false, bool progressiveJumps = false, bool mountBudgetIncludesLayout = false, Widget Function(BuildContext, int)? placeholderBuilder, int? firstLayoutFrames})`
- Method: `copyWith(...)`

### `MzSliverItemReuse` (`with Diagnosticable`)

- `const MzSliverItemReuse({int? maxPooled, Object? Function(int)? reuseKeyOf})`
- Method: `copyWith(...)`

### `MzExtentEasing` (`with Diagnosticable`)

- `const MzExtentEasing()`

### `MzSliverFocus` (`with Diagnosticable`)

- `const MzSliverFocus({bool addTraversalOrders = false, bool moveFocusOnRemove = true, MzTabStopCallback? tabStop, bool arrowKeyTraversal = false, bool Function(FocusNode)? isItemNode})`
- Method: `copyWith(...)`

### `MzMenuFocus` (`class extends StatelessWidget`)

- `const MzMenuFocus({required Widget child, Key? key, FocusScopeNode? node, bool autofocus = true})`: claims keyboard focus when a menu opens, handles arrow navigation, and restores focus when it closes

### `MzDismissIntent` (`final class extends Intent`)

- `const MzDismissIntent()`: `Escape` in a list or table sends it to the `Actions` around, to close what is open beside it before the selection is cleared
- `static bool? takesKey(BuildContext context)`, `static bool isOpenInside(BuildContext context)`, `static bool dismiss(BuildContext context)`

### `MzTabStopCallback` (`typedef`)

- `typedef MzTabStopCallback = FocusNode? Function(List<FocusNode> candidates)`

### `MzSliverCounters` (`final class`)

- `MzSliverCounters()`
- Fields (get/set): `int rowsBuilt`, `int rowsMounted`, `int rowsUnmounted`, `int rowsReused`, `int rowsParked`, `int layouts`, `int indexItemsRead`
- Methods: `void reset()`, `Map<String, int> toMap()`

### Debug Globals (3)

- `MzSliverCounters? debugMzSliverCounters` (get/set; nothing is counted while `null`, reset to `null` in test `tearDown`)
- `int Function()? debugMzSliverMountClock` (get/set; deterministic microsecond clock override for mount-budget tests)
- `bool debugAssertAllMzSliverVarsUnset(String reason)` (throws `FlutterError` in debug builds if either debug hook is non-null)

---

## Tree & Thread Guides (12)

### `MzTreeGuideStyle` (`enum`)

- Values: `solid`, `dashed`, `rounded`, `rail`, `thread`

### `MzTreeGlowDirection` (`enum`)

- Values: `parentToChild`, `childToParent`, `bidirectional`

### `MzTreeGlowEffect` (`enum`)

- Values: `comet`, `trace`, `beam`, `pulse`

### `MzTreeGuidePaintOrder` (`enum`)

- Values: `behindItems`, `aboveItems`

### `MzTreeItemInfo` (`with Diagnosticable`)

- `const MzTreeItemInfo({required int depth, bool hasChildren = false, bool expanded = false, bool isLastSibling = false, List<bool>? ancestorLines, bool connectsToPrevious = false, bool connectsToNext = false})`
- Methods: `bool hasAncestorLineAt(int level)`, `MzTreeItemInfo copyWith(...)`

### `MzTreeGuideHighlight` (`with Diagnosticable`)

- `const MzTreeGuideHighlight({MzTreeGlowDirection direction = MzTreeGlowDirection.parentToChild, MzTreeGlowEffect effect = MzTreeGlowEffect.comet, MzTreeGlowEffectBuilder? effectBuilder, double pulseLength = 0.28, Color? color, Gradient? gradient, double? strokeWidth, Color? glowColor, Gradient? glowGradient, double? glowWidth, double blurRadius = 0.0, Duration duration = const Duration(milliseconds: 900), Curve curve = Curves.easeInOut, bool repeat = false, bool traceOnHover = true, bool traceOnActive = true, MzTreeGuideGlowPredicate? alwaysGlowWhen})`
- Methods: `copyWith(...)`, `static MzTreeGuideHighlight? lerp(MzTreeGuideHighlight? a, MzTreeGuideHighlight? b, double t)`

### `MzTreeGuideDetails` (`with Diagnosticable`)

- `const MzTreeGuideDetails({required int index, required MzTreeItemInfo info, required Rect itemRect, required Rect gutterRect, MzTreeGuides guides = const MzTreeGuides(), int level = -1, double nextGap = 0.0, MzTreeItemInfo? previousInfo, MzTreeItemInfo? nextInfo, int? hoveredIndex, int? hoveredLevel, int? activeIndex, int? activeLevel, double glowProgress = 0.0, MzTreeGlowDirection? glowDirection, double glowAnchorRatio = 0.5, bool isHovered = false, bool isActive = false, bool isBranchHovered = false, bool isBranchActive = false, TextDirection textDirection = TextDirection.ltr, Axis axis = Axis.vertical, double indent = 24.0, double startIndent = 0.0, double? anchorX, double? anchorY, double anchorGap = 0.0, Rect? branchRect, Rect? gradientRect, int highlightedLevelBits = 0, bool isPinned = false})`

### `MzTreeGuides` (`with Diagnosticable`)

- Constructors: `MzTreeGuides(...)`, `MzTreeGuides.solid({double cornerRadius = 0.0, ...})`, `MzTreeGuides.dashed({double dashLength = 4.0, double dashGap = 3.0, double cornerRadius = 0.0, ...})`, `MzTreeGuides.rounded({double cornerRadius = 6.0, bool dashed = false, double dashLength = 4.0, double dashGap = 3.0, ...})`, `MzTreeGuides.rail(...)`, `MzTreeGuides.thread(...)`, `MzTreeGuides.custom({required MzTreeGuidePainter painter, ...})`
- Key fields: `style`, `color` (`Color?`, `null` defers to theme/background), `restingColor` (`Color` getter), `gradient`, `hoverColor`, `hoverGradient`, `activeColor`, `activeGradient`, `strokeWidth`, `hoverStrokeWidth`, `activeStrokeWidth`, `indent`, `startIndent`, `cornerRadius`, `dashLength`, `dashGap`, `anchorX`, `anchorY`, `anchorGap`, `connectorLength`, `railWidth`, `paintOrder`, `activeIndex`, `activeLevel`, `highlight`, `painter`, `repaint`, `onGuideTap`, `onGuideHover`
- Methods: `copyWith(...)`, `static MzTreeGuides? lerp(MzTreeGuides? a, MzTreeGuides? b, double t)`, `static void paintDefaultGuides(Canvas canvas, Rect gutterRect, MzTreeGuideDetails details)`

### `MzTreeGuideRowPainter` (`final class`)

- `MzTreeGuideRowPainter()`: paints the built-in guides row by row, for a render object of your own; keep one while the rows show and `dispose()` it afterwards
- For each paint `start(MzTreeGuides guides, {required int first, required int last, required int itemCount, required MzTreeItemInfo? Function(int index) treeInfoAt, ...})`, then for each row `moveTo(int index, MzTreeItemInfo info)` and `paint(Canvas canvas, Rect itemRect, {Rect? gutterRect, Rect? branchRect, ...})`
- `Shader? restingShaderFor(Rect rect, {bool mirrored = false})`

### Tree Guide Callback Typedefs (6)

- `MzTreeItemInfoBuilder = MzTreeItemInfo? Function(int index)`
- `MzTreeGuidePainter = void Function(Canvas canvas, Rect gutterRect, MzTreeGuideDetails details)`
- `MzTreeGuideTapCallback = void Function(int index, int level)`
- `MzTreeGuideHoverCallback = void Function(int? index, int? level)`
- `MzTreeGuideGlowPredicate = bool Function(int index, MzTreeItemInfo info)`
- `MzTreeGlowEffectBuilder = Color? Function(double position, double progress)`

---

## Semantics Injection (13)

### `MzSemanticsResolver<T>` (`with Diagnosticable`)

- Generic lazy resolver shared across `mz_slivers` and downstream packages (`MzSliverSemanticsResolver` is `typedef MzSliverSemanticsResolver = MzSemanticsResolver<MzSliverSemanticTarget>`).
- Constructors: `MzSemanticsResolver(SemanticsProperties? Function(T) builder, {Object? identity})`, `MzSemanticsResolver.identifiers(String? Function(T) builder, {Object? identity})`
- Static/const: `MzSemanticsResolver.disabled` (`MzSemanticsResolver<Never>`, assignable to any `MzSemanticsResolver<T>`), `MzSemanticsResolver.merge<R>(MzSemanticsResolver<R>? parent, MzSemanticsResolver<R>? child)`
- Members: `Object? get identity`, `bool get isDisabled`, `SemanticsProperties? resolve(T target)`
- **Inline-closure stability rule**: when constructing a resolver with an inline closure inside `build()`, pass a stable `identity` token (e.g., `'orders'` or `('orders', filter)`) so parent rebuilds compare `identity` + resolver kind instead of closure identity and avoid spurious `markNeedsSemanticsUpdate()` calls. Top-level or static tear-offs can omit `identity`.

### Shared Semantics Primitives

- `mzMergeSemanticsProperties(SemanticsProperties base, SemanticsProperties override)` — field-by-field merge across all 77 non-deprecated `SemanticsProperties` fields (handling mutually exclusive plain/attributed string pairs, `hintOverrides`, and `customSemanticsActions` map merges)
- `mzApplySemanticsProperties(SemanticsConfiguration config, SemanticsProperties properties, {TextDirection? textDirection, bool preserveRole = false, bool preserveBoundary = false})` — non-destructive overlay onto `SemanticsConfiguration`
- `MzLazySemanticsMixin` (`mixin on RenderObject`) — defers resolution until `owner?.semanticsOwner != null`, subscribes for live activation, and provides `markDirtyIfIdentifierChanged(node, config)` via `SemanticsNode.rect` toggle
- `MzSemanticsAnnotation<T>` / `RenderMzSemanticsAnnotation<T>` — lazy box-protocol render widget supporting `resolver`, `target`, `targetBuilder`, `describeBase`, `baseSignature`, `preserveRole`, `preserveBoundary`, `explicitChildNodes`, `excludeSemantics`, `textDirection`
- `MzSliverSemanticsAnnotation<T>` / `RenderMzSliverSemanticsAnnotation<T>` — lazy sliver-protocol counterpart wrapping a `sliver`

### `MzSliverSemanticTarget` (`sealed class`)

- Base target with `String? get scopeId`
- `MzSliverViewTarget({String? scopeId})` — sliver viewport container target
- `MzSliverDragHandleTarget({required int index, String? scopeId, Object? itemKey})` — drag handle target

### `MzSliverSemanticsResolver` (`typedef`)

- `typedef MzSliverSemanticsResolver = MzSemanticsResolver<MzSliverSemanticTarget>`

### `MzSliverSemantics` (`extends InheritedTheme`)

- Constructor: `MzSliverSemantics({required MzSliverSemanticsResolver resolver, required Widget child, String? scopeId, Key? key})`
- Static helpers: `MzSliverSemantics.merge({required Widget child, MzSliverSemanticsResolver? resolver, String? scopeId, Key? key})`, `MzSliverSemantics.of(context)`, `MzSliverSemantics.maybeOf(context)`, `MzSliverSemantics.scopeIdOf(context)`
- Wired into `MzSliver` (`semantics`, `semanticsId`) and `MzDragHandle` (`semantics`, `semanticsIdentifier`)
