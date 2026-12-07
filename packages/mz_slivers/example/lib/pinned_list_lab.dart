// ignore_for_file: public_member_api_docs
// ignore_for_file: avoid_setters_without_getters, cascade_invocations
// ignore_for_file: library_private_types_in_public_api
// ignore_for_file: avoid_redundant_argument_values, comment_references
// ignore_for_file: lines_longer_than_80_chars, prefer_const_constructors

import 'package:flutter/material.dart';
import 'package:mz_sliver_example/data/keyed_rows.dart';
import 'package:mz_sliver_example/widgets/editable_cell.dart';
import 'package:mz_sliver_example/widgets/mz_pinned_section_list_view.dart';
import 'package:mz_slivers/mz_slivers.dart';

// ============================================================================
// Demo screen
// ============================================================================

class PinnedListLab extends StatefulWidget {
  const PinnedListLab({super.key});

  @override
  State<PinnedListLab> createState() => _PinnedListLabState();
}

enum _LayoutMode {
  list('List', Icons.view_list_outlined),
  gridFixed2('Grid · 2 cols', Icons.view_column_outlined),
  gridFixed3('Grid · 3 cols', Icons.grid_3x3),
  gridMaxExtent('Grid · maxExtent', Icons.dashboard_outlined),
  gridSquare('Grid · square', Icons.grid_on_outlined),
  // Staggered grid: measured rows go into the shortest column. Rows get
  // varied heights in this mode so the stagger shows.
  masonry('Masonry', Icons.view_quilt_outlined),
  // Tree mode is a list under the hood (no grid delegate) — what
  // changes is the item list itself: items inherit a tree-depth from
  // their enclosing city header and every row's builder is wrapped in
  // a `_TreeFrame` that draws ancestor guide lines + indentation.
  // Pinned headers / footers still pin; the demo shows that the pin
  // chain and tree indentation are independent uses of `depth`.
  tree('Tree', Icons.account_tree_outlined);

  const _LayoutMode(this.label, this.icon);
  final String label;
  final IconData icon;
}

// ============================================================================
// Reorder demo options + dialog
// ============================================================================
//
// Every MzReorderConfig knob is wired to a piece of state in
// `_ReorderOptions` and exposed via the settings dialog so each
// feature can be visually verified without code changes.

enum _CanDragMode {
  itemsOnly('Items only'),
  all('All items (incl. headers)'),
  none('Disabled');

  const _CanDragMode(this.label);
  final String label;
}

enum _CanDropMode {
  any('Any item'),
  sameCity('Within same city'),
  sameCountry('Within same country'),
  sameRegion('Within same region');

  const _CanDropMode(this.label);
  final String label;
}

enum _SourceVisualMode {
  placeholder('Placeholder (invisible)'),
  ghost('Ghost (faded)'),
  original('Show normally');

  const _SourceVisualMode(this.label);
  final String label;
}

enum _ProxyMode {
  elevated('Material elevation'),
  original('No decoration');

  const _ProxyMode(this.label);
  final String label;
}

enum _IndicatorMode {
  // Lets `MzReorderConfig`'s built-in default kick in: no indicator
  // when `displaceDuringDrag` is true (cells already convey the gap),
  // line/highlight fallback when displacement is off.
  auto('Auto (follows displacement setting)'),
  line('Drop-edge line'),
  highlight('Highlight target'),
  none('No indicator');

  const _IndicatorMode(this.label);
  final String label;
}

/// Bundle of reorder-related toggles surfaced in the settings dialog.
///
/// A [ChangeNotifier] so the lab's body and the reorder-toggle icon can
/// subscribe to it via `ListenableBuilder`/`AnimatedBuilder` — flipping
/// any field rebuilds only those leaves instead of the entire lab tree.
class _ReorderOptions extends ChangeNotifier {
  bool _enabled = false;
  bool get enabled => _enabled;
  set enabled(bool v) {
    if (_enabled == v) return;
    _enabled = v;
    notifyListeners();
  }

  bool _longPressEnabled = true;
  bool get longPressEnabled => _longPressEnabled;
  set longPressEnabled(bool v) {
    if (_longPressEnabled == v) return;
    _longPressEnabled = v;
    notifyListeners();
  }

  bool _displaceDuringDrag = true;
  bool get displaceDuringDrag => _displaceDuringDrag;
  set displaceDuringDrag(bool v) {
    if (_displaceDuringDrag == v) return;
    _displaceDuringDrag = v;
    notifyListeners();
  }

  bool _strictTypeMatching = true;
  bool get strictTypeMatching => _strictTypeMatching;
  set strictTypeMatching(bool v) {
    if (_strictTypeMatching == v) return;
    _strictTypeMatching = v;
    notifyListeners();
  }

  _CanDragMode _canDrag = _CanDragMode.itemsOnly;
  _CanDragMode get canDrag => _canDrag;
  set canDrag(_CanDragMode v) {
    if (_canDrag == v) return;
    _canDrag = v;
    notifyListeners();
  }

  _CanDropMode _canDrop = _CanDropMode.sameCity;
  _CanDropMode get canDrop => _canDrop;
  set canDrop(_CanDropMode v) {
    if (_canDrop == v) return;
    _canDrop = v;
    notifyListeners();
  }

  _SourceVisualMode _sourceVisual = _SourceVisualMode.placeholder;
  _SourceVisualMode get sourceVisual => _sourceVisual;
  set sourceVisual(_SourceVisualMode v) {
    if (_sourceVisual == v) return;
    _sourceVisual = v;
    notifyListeners();
  }

  _ProxyMode _proxy = _ProxyMode.elevated;
  _ProxyMode get proxy => _proxy;
  set proxy(_ProxyMode v) {
    if (_proxy == v) return;
    _proxy = v;
    notifyListeners();
  }

  _IndicatorMode _indicator = _IndicatorMode.auto;
  _IndicatorMode get indicator => _indicator;
  set indicator(_IndicatorMode v) {
    if (_indicator == v) return;
    _indicator = v;
    notifyListeners();
  }

  double _pickupAnimationMs = 250;
  double get pickupAnimationMs => _pickupAnimationMs;
  set pickupAnimationMs(double v) {
    if (_pickupAnimationMs == v) return;
    _pickupAnimationMs = v;
    notifyListeners();
  }

  double _displaceAnimationMs = 200;
  double get displaceAnimationMs => _displaceAnimationMs;
  set displaceAnimationMs(double v) {
    if (_displaceAnimationMs == v) return;
    _displaceAnimationMs = v;
    notifyListeners();
  }

  double _autoScrollerVelocityScalar = 50;
  double get autoScrollerVelocityScalar => _autoScrollerVelocityScalar;
  set autoScrollerVelocityScalar(double v) {
    if (_autoScrollerVelocityScalar == v) return;
    _autoScrollerVelocityScalar = v;
    notifyListeners();
  }
}

class _PinnedListLabState extends State<PinnedListLab> {
  // ---- State as ValueNotifiers ----------------------------------------
  //
  // Each toggle lives in its own [ValueNotifier]; consumers subscribe via
  // [ValueListenableBuilder] (or [ListenableBuilder] for combinations).
  // Flipping any one notifier rebuilds only the leaves bound to it — the
  // Scaffold, the AppBar's sibling toolbar icons, and any unrelated body
  // section all stay in place.

  final ValueNotifier<Axis> _axis = ValueNotifier(Axis.vertical);
  final ValueNotifier<bool> _reverse = ValueNotifier(false);
  final ValueNotifier<_LayoutMode> _layoutMode = ValueNotifier(
    _LayoutMode.list,
  );
  final ValueNotifier<bool> _spaced = ValueNotifier(false);

  /// Composition demo: when on, the lab places the MzSliver inside
  /// a CustomScrollView with a representative mix of Flutter sliver
  /// siblings BEFORE and AFTER it. Vertical-axis only — SliverAppBar
  /// requires it.
  final ValueNotifier<bool> _composeWithSiblings = ValueNotifier(false);

  /// Pin-chain release behaviour:
  ///   false = Model A (default) — chain stays pinned until the
  ///           section's content has fully scrolled past.
  ///   true  = Model B — chain slides off proportionally as the
  ///           trailing sibling sliver enters the viewport.
  final ValueNotifier<bool> _pinChainSlidesIntoSibling = ValueNotifier(false);

  /// Global `itemExtent` contract. When true, pass `56` to the sliver
  /// — every item is laid out with `tightFor(mainAxisExtent: 56)` and
  /// the renderer skips the measure-and-reconcile path. When false,
  /// pass null — items self-size, exercising the dynamic-content path.
  final ValueNotifier<bool> _itemExtentEnabled = ValueNotifier(true);

  /// Arrow-key directional focus traversal. When true, MzSliver
  /// re-binds arrow keys to DirectionalFocusIntent so up/down step
  /// between items and left/right walks within an item's row.
  final ValueNotifier<bool> _arrowKeysTraverseFocus = ValueNotifier(false);

  /// Animates layout changes (list ↔ grid ↔ masonry, spacing): rows slide
  /// to their new places.
  final ValueNotifier<bool> _animateLayout = ValueNotifier(true);

  /// The current item list. Recomputed only when the axis flips or the
  /// layout-mode toggles in/out of tree mode (those change the item
  /// content). Other toggles leave the item list untouched.
  late final ValueNotifier<_Sample> _sampleNotifier = ValueNotifier(
    _buildSampleItems(axis: _axis.value),
  );

  /// Owned scroll controller so axis / reverse flips can explicitly
  /// reset the scroll position without re-keying the entire widget
  /// tree. Re-keying would destroy the sliver renderer + every item
  /// element + all `TextEditingController`s in [_PersonStore] — a huge
  /// allocation churn visible in profiler memory traces. Keeping the
  /// widget identity stable lets the renderer hot-swap layouts
  /// (list ↔ grid, spaced ↔ not) via the data/layout split with zero
  /// element teardown.
  final ScrollController _scrollController = ScrollController();

  /// Per-item mutable state for the demo's cell widgets — checked
  /// value + field controllers, keyed by item id. See [_PersonStore].
  /// Provided to descendants via [_PersonStoreScope] wrapping the lab
  /// body, so the cell builders don't need to be regenerated when
  /// state changes.
  final _PersonStore _personStore = _PersonStore();

  /// Re-build the item list. `_PersonRow` reads `axis` from its
  /// constructor (avoids registering every cell as a `Scrollable`
  /// inherited-dependency), so the builder closures have to be
  /// re-bound when the axis flips. Tree mode also changes the item
  /// list (wrapped builders + depth field on items).
  void _rebuildSample() {
    _sampleNotifier.value = _buildSampleItems(
      axis: _axis.value,
      tree: _isTreeMode,
      staggered: _isMasonryMode,
    );
  }

  /// Resets scroll to 0 once the new widget tree (with possibly
  /// different scroll axis) has been laid out. Used on axis / reverse
  /// flips — those flip the meaning of `scrollOffset` and a stale
  /// pixel value from the previous orientation would land somewhere
  /// nonsensical. Layout-mode + spaced flips don't need this; they
  /// keep the same axis so the existing scroll position stays valid.
  void _resetScrollAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_scrollController.hasClients) return;
      _scrollController.jumpTo(0);
    });
  }

  final _ReorderOptions _reorderOpts = _ReorderOptions();

  @override
  void initState() {
    super.initState();
    // Axis flip → rebuild item list (axis-aware `_PersonRow`) + reset
    // scroll. Reverse flip → reset scroll only.
    _axis.addListener(() {
      _rebuildSample();
      _resetScrollAfterFrame();
    });
    _reverse.addListener(_resetScrollAfterFrame);
    // Layout mode flip — only tree-mode entry/exit changes the item
    // list. List ↔ grid is a pure layout swap.
    var wasTree = _isTreeMode;
    var wasMasonry = _isMasonryMode;
    _layoutMode.addListener(() {
      final nowTree = _isTreeMode;
      final nowMasonry = _isMasonryMode;
      if (wasTree != nowTree || wasMasonry != nowMasonry) {
        wasTree = nowTree;
        wasMasonry = nowMasonry;
        _rebuildSample();
      }
    });
  }

  @override
  void dispose() {
    _axis.dispose();
    _reverse.dispose();
    _layoutMode.dispose();
    _spaced.dispose();
    _composeWithSiblings.dispose();
    _pinChainSlidesIntoSibling.dispose();
    _itemExtentEnabled.dispose();
    _arrowKeysTraverseFocus.dispose();
    _animateLayout.dispose();
    _sampleNotifier.dispose();
    _reorderOpts.dispose();
    _personStore.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Returns the id of the nearest pin-to-top header at or above
  /// [pinDepth] for item [i]. Used by the canDrop hook to gate moves
  /// to "same city / country / region".
  ///
  /// Groups follow position and level, so this walks back to the nearest
  /// header at level `pinDepth` (0 = region, 1 = country, 2 = city); a
  /// footer at that level or above on the way closes the group.
  String? _nearestHeaderId(int i, int pinDepth) {
    final items = _sampleNotifier.value.items;
    if (i < 0 || i >= items.length) return null;
    for (var j = i - 1; j >= 0; j--) {
      final kind = items[j].kind;
      final level = kind.level;
      if (level == null || level > pinDepth) continue;
      if (kind.isFooter) return null;
      if (level < pinDepth) return null;
      return items[j].id;
    }
    return null;
  }

  /// Build a `MzReorderConfig` from the current `_ReorderOptions`,
  /// or `null` when reorder is disabled.
  MzReorderConfig? _buildReorderConfig() {
    if (!_reorderOpts.enabled) return null;
    final opts = _reorderOpts;

    bool canDrag(int index) {
      switch (opts.canDrag) {
        case _CanDragMode.itemsOnly:
          return _sampleNotifier.value.items[index].kind.isItem;
        case _CanDragMode.all:
          return true;
        case _CanDragMode.none:
          return false;
      }
    }

    // The list has no kind rule of its own: the lab keeps items among
    // items and headers among headers with its own canDropTo.
    bool sameKind(int from, int to) {
      if (!opts.strictTypeMatching) return true;
      final rows = _sampleNotifier.value.items;
      if (to >= rows.length) return false;
      final a = rows[from].kind;
      final b = rows[to].kind;
      return a.isItem == b.isItem &&
          a.isHeader == b.isHeader &&
          a.isFooter == b.isFooter;
    }

    bool canDrop(int from, int to) {
      if (!sameKind(from, to)) return false;
      switch (opts.canDrop) {
        case _CanDropMode.any:
          return true;
        case _CanDropMode.sameCity:
          final a = _nearestHeaderId(from, 2);
          return a != null && a == _nearestHeaderId(to, 2);
        case _CanDropMode.sameCountry:
          final a = _nearestHeaderId(from, 1);
          return a != null && a == _nearestHeaderId(to, 1);
        case _CanDropMode.sameRegion:
          final a = _nearestHeaderId(from, 0);
          return a != null && a == _nearestHeaderId(to, 0);
      }
    }

    final sourceMode = switch (opts.sourceVisual) {
      _SourceVisualMode.placeholder => MzDragSourceMode.hidden,
      _SourceVisualMode.ghost => MzDragSourceMode.ghost,
      _SourceVisualMode.original => MzDragSourceMode.original,
    };
    final proxy = switch (opts.proxy) {
      _ProxyMode.elevated => MzProxyDecorators.elevated,
      _ProxyMode.original => MzProxyDecorators.original,
    };
    // `auto` ⇒ pass null so `MzReorderConfig`'s built-in policy decides
    // (no indicator when displaceDuringDrag is true, sensible fallback
    // otherwise).
    final indicator = switch (opts.indicator) {
      _IndicatorMode.auto => null,
      _IndicatorMode.line => const MzLineDropIndicator(),
      _IndicatorMode.highlight => const MzHighlightDropIndicator(),
      _IndicatorMode.none => null, // no indicator
    };
    return MzReorderConfig(
      canDrag: canDrag,
      // A drop lands next to a row canDrop accepts.
      canDropTo: (drop) => [
        drop.beforeIndex,
        drop.afterIndex,
      ].any((i) => i != null && canDrop(drop.fromIndex, i)),
      longPressEnabled: opts.longPressEnabled,
      proxyDecorator: proxy,
      dragSourceMode: sourceMode,
      dragSourceOpacity: 0.4,
      dropIndicator: indicator,
      motion: MzReorderMotion(
        displaceDuringDrag: opts.displaceDuringDrag,
        displaceAnimationDuration: Duration(
          milliseconds: opts.displaceAnimationMs.round(),
        ),
        pickupAnimationDuration: Duration(
          milliseconds: opts.pickupAnimationMs.round(),
        ),
        autoScrollerVelocityScalar: opts.autoScrollerVelocityScalar,
      ),
      onReorderStart: (i) {
        debugPrint('[reorder] onReorderStart i=$i');
      },
      onReorderEnd: (end) {
        debugPrint('[reorder] onReorderEnd $end');
      },
      // A row moves alone; a dragged header moves its section in one step.
      onReorder: (drop) {
        // Replace the item list with a fresh List instance so the
        // data delegate's `dataChanged` (which compares list identity
        // via `dataVersion`) detects the change. Mutating in place
        // would leave the reference identical and the renderer
        // wouldn't reflow.
        final current = _sampleNotifier.value;
        final newItems = List<_LabRow>.from(current.items);
        final from = drop.indices.first;
        final moved = newItems.sublist(from, from + drop.count);
        newItems
          ..removeRange(from, from + drop.count)
          ..insertAll(drop.toIndex, moved);
        _sampleNotifier.value = _Sample(
          items: newItems,
          totalPeople: current.totalPeople,
        );
      },
    );
  }

  Future<void> _openReorderSettings() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => _ReorderSettingsDialog(options: _reorderOpts),
    );
  }

  /// Build the `SliverGridDelegate` for the current layout mode, or
  /// `null` for plain list. Headers/footers always stay full-width;
  /// only items pack into the grid.
  ///
  /// Grid mode's *between-cell* spacing comes from Flutter's grid
  /// delegate (the framework can't reach inside it), so the
  /// `_spaced` toggle re-creates the delegate with bigger gaps —
  /// our framework's `spacing` knob only applies in list mode.
  SliverGridDelegate? _gridDelegateFor(
    _LayoutMode mode, {
    required bool spaced,
    Axis axis = Axis.vertical,
  }) {
    final gap = spaced ? 12.0 : 4.0;
    // childAspectRatio is cross over main extent: keep tiles wide in a
    // horizontal scroll too.
    double wide(double ratio) => axis == Axis.vertical ? ratio : 1 / ratio;
    switch (mode) {
      case _LayoutMode.list:
        return null;
      case _LayoutMode.gridFixed2:
        // 540 / 2 = 270-px cells, aspect 4.0 → ~67-px cell height
        // (fits the 56-px _PersonRow with breathing room).
        return SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          childAspectRatio: wide(4),
          crossAxisSpacing: gap,
          mainAxisSpacing: gap,
        );
      case _LayoutMode.gridFixed3:
        // 540 / 3 = 180-px cells, aspect 2.5 → 72-px cell height.
        return SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          childAspectRatio: wide(2.5),
          crossAxisSpacing: gap,
          mainAxisSpacing: gap,
        );
      case _LayoutMode.gridMaxExtent:
        // Cells at most 220 wide → 540 packs 3 cols, 360 packs 2,
        // narrower viewports collapse to 1. Aspect 3 → 73-px height.
        return SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 220,
          childAspectRatio: wide(3),
          crossAxisSpacing: gap,
          mainAxisSpacing: gap,
        );
      case _LayoutMode.gridSquare:
        // Responsive square cells. Column count grows as the viewport
        // widens (resize the window to see — at 540 you get 3 cols,
        // 1200 → ~7 cols, etc). Aspect 1.0 → cells stay square.
        return SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 160,
          crossAxisSpacing: gap,
          mainAxisSpacing: gap,
        );
      case _LayoutMode.masonry:
        // Masonry has its own layout; see `_masonryColumns`.
        return null;
      case _LayoutMode.tree:
        // Tree visualisation is built on top of the list layout — no
        // grid delegate, headers/footers pin as usual.
        return null;
    }
  }

  /// Masonry mode: varied padding gives rows different heights.
  static Widget _stagger(bool staggered, int number, Widget row) => staggered
      ? Padding(
          padding: EdgeInsets.symmetric(vertical: (number * 7 % 5) * 12.0),
          child: row,
        )
      : row;

  bool get _isTreeMode => _layoutMode.value == _LayoutMode.tree;
  bool get _isMasonryMode => _layoutMode.value == _LayoutMode.masonry;

  /// Masonry column count for the current layout mode; null when not
  /// masonry.
  int? get _masonryColumns => _isMasonryMode ? 3 : null;

  /// Duration of animated layout changes; null when off.
  Duration? get _layoutTransition =>
      _animateLayout.value ? const Duration(milliseconds: 300) : null;

  /// Region (depth 0) → Country (depth 1) → City (depth 2) → People (item).
  /// Sizes are intentionally non-uniform so transitions get exercised at
  /// every depth pair — small countries, large countries, single-city
  /// countries, etc. ~250 items total which is enough to feel real
  /// without overloading the no-virtualization layout pass.
  ///
  /// When [tree] is true the same hierarchy is rendered as an indented
  /// tree: each item's builder is wrapped in `_TreeFrame(depth: …)` so
  /// ancestor guide lines and per-level indentation appear, and items
  /// are framed at depth 3 (one below the city header at level 2). Pin
  /// behaviour is unchanged: the headers' and footers' levels
  /// (`MzSliverItemKind.header(level:)`) are both the pin grouping
  /// level and the tree nesting level.
  static _Sample _buildSampleItems({
    required Axis axis,
    bool tree = false,
    bool staggered = false,
  }) {
    // (region, [(country, [(city, peopleCount), ...]), ...])
    //
    // Cities with 50+ people exercise virtualization within a single
    // city — items below the viewport+cache should be unmounted, and
    // the city header should still pin smoothly.
    const data = <(String, List<(String, List<(String, int)>)>)>[
      (
        'Americas',
        [
          (
            'United States',
            [
              ('New York', 60),
              ('San Francisco', 45),
              ('Chicago', 30),
              ('Austin', 20),
            ],
          ),
          ('Canada', [('Toronto', 35), ('Vancouver', 25), ('Montréal', 18)]),
          ('Brazil', [('São Paulo', 40), ('Rio de Janeiro', 22)]),
        ],
      ),
      (
        'EMEA',
        [
          (
            'United Kingdom',
            [('London', 55), ('Manchester', 18), ('Edinburgh', 12)],
          ),
          ('Germany', [('Berlin', 40), ('Munich', 25), ('Hamburg', 18)]),
          ('France', [('Paris', 50), ('Lyon', 15)]),
          ('Spain', [('Madrid', 28), ('Barcelona', 20)]),
          // A single-city country — exercises depth-1 with only one
          // depth-2 child.
          ('Netherlands', [('Amsterdam', 30)]),
        ],
      ),
      (
        'APAC',
        [
          ('Japan', [('Tokyo', 70), ('Osaka', 28), ('Kyoto', 12)]),
          (
            'India',
            [
              ('Bengaluru', 50),
              ('Mumbai', 38),
              ('Delhi', 30),
              ('Hyderabad', 18),
            ],
          ),
          ('Australia', [('Sydney', 28), ('Melbourne', 22)]),
          ('Singapore', [('Singapore', 35)]),
        ],
      ),
      (
        'Africa',
        [
          ('Nigeria', [('Lagos', 24), ('Abuja', 12)]),
          ('South Africa', [('Cape Town', 18), ('Johannesburg', 18)]),
          ('Kenya', [('Nairobi', 15)]),
        ],
      ),
    ];

    final items = <_LabRow>[];
    var personCounter = 0;
    var totalPeople = 0;

    // In tree mode we suppress the headers' / footers' inner indent
    // (they hard-code `padding-left: 16/24/36/...`) because `_TreeFrame`
    // owns all of the indentation. The frame is a no-op at depth 0,
    // so wrapping every item keeps the closure shape uniform.
    Widget treeWrap(int depth, Widget child) =>
        tree ? _TreeFrame(depth: depth, child: child) : child;

    for (final (region, countries) in data) {
      final regionId = 'region:$region';
      items.add(
        _LabRow(
          id: regionId,
          kind: const MzSliverItemKind.header(level: 0),
          builder: (ctx) =>
              treeWrap(0, _RegionHeader(name: region, indent: tree ? 8 : null)),
        ),
      );
      for (final (country, cities) in countries) {
        final countryId = 'country:$region/$country';
        items.add(
          _LabRow(
            id: countryId,
            kind: const MzSliverItemKind.header(level: 1),
            builder: (ctx) => treeWrap(
              1,
              _CountryHeader(name: country, indent: tree ? 8 : null),
            ),
          ),
        );
        for (final (city, peopleCount) in cities) {
          final cityId = 'city:$region/$country/$city';
          items.add(
            _LabRow(
              id: cityId,
              kind: const MzSliverItemKind.header(level: 2),
              builder: (ctx) => treeWrap(
                2,
                _CityHeader(
                  name: city,
                  count: peopleCount,
                  indent: tree ? 8 : null,
                ),
              ),
            ),
          );
          for (var i = 0; i < peopleCount; i++) {
            personCounter++;
            final number = personCounter;
            final cityName = city;
            final personId = 'person:$number';
            // No declared height — the item widget self-measures so
            // the same item list works in either scroll axis (height
            // becomes width when horizontal). The sliver's measure-
            // and-reconcile path is the same code for both modes.
            items.add(
              _LabRow(
                id: personId,
                kind: MzSliverItemKind.item,
                builder: (ctx) => treeWrap(
                  3,
                  _stagger(
                    staggered,
                    number,
                    _PersonRow(
                      itemId: personId,
                      name: 'Member #$number',
                      city: cityName,
                      axis: axis,
                    ),
                  ),
                ),
              ),
            );
          }
          totalPeople += peopleCount;
          // City-level footer: pinned at the bottom while the city is
          // in view.
          final cityCount = peopleCount;
          items.add(
            _LabRow(
              id: 'city-foot:$region/$country/$city',
              kind: const MzSliverItemKind.footer(level: 2),
              builder: (ctx) => treeWrap(
                2,
                _CityFooter(count: cityCount, indent: tree ? 8 : null),
              ),
            ),
          );
        }
        // Country-level footer stacks above the city footer.
        items.add(
          _LabRow(
            id: 'country-foot:$region/$country',
            kind: const MzSliverItemKind.footer(level: 1),
            builder: (ctx) => treeWrap(
              1,
              _CountryFooter(name: country, indent: tree ? 8 : null),
            ),
          ),
        );
      }
      // Region-level footer: bottom-most pinned footer.
      items.add(
        _LabRow(
          id: 'region-foot:$region',
          kind: const MzSliverItemKind.footer(level: 0),
          builder: (ctx) =>
              treeWrap(0, _RegionFooter(name: region, indent: tree ? 8 : null)),
        ),
      );
    }

    return _Sample(items: items, totalPeople: totalPeople);
  }

  @override
  Widget build(BuildContext context) {
    // Build is intentionally minimal — Scaffold + AppBar + body shell.
    // Every leaf that depends on a flag subscribes to its own
    // [ValueNotifier] via [ValueListenableBuilder], so toggling one
    // flag rebuilds only that leaf (and the body, which actually
    // consumes the new value). Siblings stay in place.
    final actions = <Widget>[
      // Layout picker — segmented icon buttons. One click = one
      // layout swap. Each segment shows just the layout's icon;
      // tooltip carries the human-readable label. Rebuilds only
      // when the layout-mode notifier flips.
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: ValueListenableBuilder<_LayoutMode>(
          valueListenable: _layoutMode,
          builder: (_, mode, __) => SegmentedButton<_LayoutMode>(
            showSelectedIcon: false,
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              ),
            ),
            segments: [
              for (final m in _LayoutMode.values)
                ButtonSegment<_LayoutMode>(
                  value: m,
                  icon: Tooltip(
                    message: m.label,
                    child: Icon(m.icon, size: 18),
                  ),
                ),
            ],
            selected: {mode},
            // List ↔ grid is a pure layout swap — item widgets stay
            // mounted (data unchanged → no `performRebuild`
            // cascade). The `_PersonRow` State (focused TextField,
            // checkbox value) survives. Tree mode is the one
            // exception — it changes the item list itself; the
            // listener on `_layoutMode` rebuilds the sample.
            onSelectionChanged: (s) => _layoutMode.value = s.first,
          ),
        ),
      ),
      // Axis toggle (vertical ↔ horizontal).
      ValueListenableBuilder<Axis>(
        valueListenable: _axis,
        builder: (_, axis, __) => _ToolbarIconToggle(
          tooltip: axis == Axis.horizontal
              ? 'Switch to vertical scroll'
              : 'Switch to horizontal scroll',
          icon: Icons.swap_horiz,
          value: axis == Axis.horizontal,
          onChanged: (v) => _axis.value = v ? Axis.horizontal : Axis.vertical,
        ),
      ),
      // Reverse toggle. The icon shape depends on the current axis,
      // so subscribe to both notifiers via `Listenable.merge` and
      // sample each `.value` inside the builder.
      ListenableBuilder(
        listenable: Listenable.merge([_reverse, _axis]),
        builder: (_, __) {
          final reverse = _reverse.value;
          final axis = _axis.value;
          return _ToolbarIconToggle(
            tooltip: reverse ? 'Reverse on (click to disable)' : 'Reverse off',
            icon: axis == Axis.horizontal
                ? Icons.format_textdirection_r_to_l
                : Icons.unfold_more,
            value: reverse,
            onChanged: (v) => _reverse.value = v,
          );
        },
      ),
      // Spacing toggle.
      ValueListenableBuilder<bool>(
        valueListenable: _spaced,
        builder: (_, spaced, __) => _ToolbarIconToggle(
          tooltip: spaced ? 'Spaced on (click to disable)' : 'Spaced off',
          icon: Icons.space_bar,
          value: spaced,
          onChanged: (v) => _spaced.value = v,
        ),
      ),
      // Composition demo (vertical-only — SliverAppBar requires it).
      ListenableBuilder(
        listenable: Listenable.merge([_composeWithSiblings, _axis]),
        builder: (_, __) {
          if (_axis.value != Axis.vertical) return const SizedBox.shrink();
          final on = _composeWithSiblings.value;
          return _ToolbarIconToggle(
            tooltip: on
                ? 'Composition demo on (click to disable)'
                : 'Compose with Flutter sliver siblings',
            icon: Icons.layers,
            value: on,
            onChanged: (v) => _composeWithSiblings.value = v,
          );
        },
      ),
      // Pin-chain release knob.
      ValueListenableBuilder<bool>(
        valueListenable: _pinChainSlidesIntoSibling,
        builder: (_, on, __) => _ToolbarIconToggle(
          tooltip: on
              ? 'Pin chain slides into sibling (click to switch to '
                    'pin-until-section-end)'
              : 'Pin chain pins until section end (click to switch '
                    'to slide-into-sibling)',
          icon: Icons.vertical_align_top,
          value: on,
          onChanged: (v) => _pinChainSlidesIntoSibling.value = v,
        ),
      ),
      // Global itemExtent toggle.
      ValueListenableBuilder<bool>(
        valueListenable: _itemExtentEnabled,
        builder: (_, on, __) => _ToolbarIconToggle(
          tooltip: on
              ? 'itemExtent: 56 (rigid — fast path; click to '
                    'switch to dynamic content)'
              : 'itemExtent: null (dynamic — measure-and-reconcile; '
                    'click to re-enable rigid fast path)',
          icon: Icons.straighten,
          value: on,
          onChanged: (v) => _itemExtentEnabled.value = v,
        ),
      ),
      // Arrow-key directional focus toggle.
      ValueListenableBuilder<bool>(
        valueListenable: _arrowKeysTraverseFocus,
        builder: (_, on, __) => _ToolbarIconToggle(
          tooltip: on
              ? 'Arrows: directional focus (click to restore '
                    'platform default — arrows scroll on web)'
              : 'Arrows: platform default — scroll on web / focus '
                    'on native (click to force directional focus)',
          icon: Icons.keyboard,
          value: on,
          onChanged: (v) => _arrowKeysTraverseFocus.value = v,
        ),
      ),
      // Animated layout changes toggle.
      ValueListenableBuilder<bool>(
        valueListenable: _animateLayout,
        builder: (_, on, _) => _ToolbarIconToggle(
          tooltip: on
              ? 'Layout changes animate (click to switch at once)'
              : 'Layout changes switch at once (click to animate)',
          icon: Icons.animation,
          value: on,
          onChanged: (v) => _animateLayout.value = v,
        ),
      ),
      const SizedBox(width: 4),
      const VerticalDivider(width: 1, indent: 12, endIndent: 12),
      const SizedBox(width: 4),
      // Reorder settings button. Rebuilds only when the
      // `_reorderOpts` `ChangeNotifier` fires.
      ListenableBuilder(
        listenable: _reorderOpts,
        builder: (context, __) {
          final cs = Theme.of(context).colorScheme;
          return IconButton(
            icon: Icon(
              _reorderOpts.enabled ? Icons.swap_vert : Icons.swap_vert_outlined,
              color: _reorderOpts.enabled ? cs.primary : null,
            ),
            tooltip: 'Reorder settings',
            onPressed: _openReorderSettings,
          );
        },
      ),
      const SizedBox(width: 8),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        // Too narrow for the toolbar beside the title: it moves to a
        // scrolling strip under it.
        final narrow = constraints.maxWidth < 900;
        return Scaffold(
          appBar: AppBar(
            // Hosts (the gallery) carry the back button.
            automaticallyImplyLeading: false,
            titleSpacing: 12,
            title: ListenableBuilder(
              listenable: _sampleNotifier,
              builder: (_, __) {
                final s = _sampleNotifier.value;
                return Text(
                  '${s.items.length} items   ·   ${s.totalPeople} people',
                  style: const TextStyle(fontSize: 12),
                );
              },
            ),
            actions: narrow ? null : actions,
            bottom: narrow
                ? PreferredSize(
                    preferredSize: const Size.fromHeight(48),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        height: 48,
                        child: Row(children: actions),
                      ),
                    ),
                  )
                : null,
          ),
          body: _PersonStoreScope(
            store: _personStore,
            child: _LabBody(state: this),
          ),
        );
      },
    );
  }

  /// Default body — single MzSliver in its own CustomScrollView
  /// via the demo's convenience wrapper. No sibling slivers, so the
  /// overlap doesn't apply.
  ///
  /// Reads body-relevant flag values from notifiers via the caller's
  /// `ListenableBuilder` — so this method itself isn't called
  /// directly, it's invoked from inside [_LabBody.build].
  Widget _buildList() {
    return MzPinnedSectionListView(
      // NO ValueKey on the outer widget. Layout-mode and spaced flips
      // are handled as layout hot-swaps (renderer's shouldRelayout
      // → relayout only, no element teardown). For axis / reverse
      // flips the widget identity stays the same too — we just reset
      // scroll position post-frame via `_resetScrollAfterFrame()` so
      // a stale pixel offset from the previous orientation doesn't
      // carry over.
      controller: _scrollController,
      // Horizontal rows are columns as wide as their content.
      delegate: _rowsDelegate(
        _sampleNotifier.value.items,
        itemExtent: !_itemExtentEnabled.value
            ? null
            : _axis.value == Axis.horizontal
            ? _horizontalItemMainExtent
            : 56,
      ),
      scrollDirection: _axis.value,
      reverse: _reverse.value,
      gridDelegate: _gridDelegateFor(
        _layoutMode.value,
        spaced: _spaced.value,
        axis: _axis.value,
      ),
      spacing: _spaced.value ? 6 : 0,
      padding: _spaced.value
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 16)
          : EdgeInsets.zero,
      pinChainSlidesIntoSibling: _pinChainSlidesIntoSibling.value,
      arrowKeysTraverseFocus: _arrowKeysTraverseFocus.value,
      masonryColumns: _masonryColumns,
      layoutTransitionDuration: _layoutTransition,
      // Same reorder config drives both list and grid layouts. Grid
      // layouts set `supportsTwoAxisReorder = true`, which unlocks
      // free 2-D proxy motion and the rect-containment gap algorithm
      // — try picking up an item in any grid mode and dragging it to
      // a different row AND column.
      reorder: _buildReorderConfig(),
    );
  }

  /// Composition demo. Places the MzSliver inside a
  /// [CustomScrollView] with a representative mix of Flutter sliver
  /// siblings BEFORE and AFTER it:
  ///
  ///   1. [SliverAppBar] (pinned + expandable) — top.
  ///   2. [SliverGrid] — a small 4-tile grid that scrolls naturally,
  ///      verifying composition with grid layouts.
  ///   3. [SliverPersistentHeader] (pinned) — a filter-bar style
  ///      persistent header to verify multiple pinned siblings stack.
  ///   4. [SliverToBoxAdapter] — a banner.
  ///   5. [SliverPadding] wrapping a marker — verifies padded
  ///      composition.
  ///   6. **MzSliver** — the star.
  ///   7. [SliverPadding] (bottom gutter).
  ///   8. [SliverList] (50 rows) — verifies the renderer hands off
  ///      to a long trailing sliver cleanly.
  ///   9. [SliverToBoxAdapter] — "End of content" footer.
  ///  10. [SliverFillRemaining] — fills the leftover viewport if the
  ///      content is shorter than the viewport.
  ///
  /// Each sibling uses a distinct background colour so it's clear
  /// which sliver is which when scrolling. Pinned siblings up top
  /// stack with MzSliver's own pinned chain — verifying that
  /// `constraints.overlap` flows correctly into our pin math.
  Widget _buildComposedWithSiblings() {
    final spaced = _spaced.value;
    final delegate = _gridDelegateFor(_layoutMode.value, spaced: spaced);
    final itemExtent = _itemExtentEnabled.value ? 56.0 : null;
    final columns = _masonryColumns;
    final mzList = MzSliver(
      layoutTransition: AnimationStyle(duration: _layoutTransition),
      pinning: MzSliverPinning(
        release: _pinChainSlidesIntoSibling.value
            ? MzPinRelease.slide
            : MzPinRelease.atEnd,
      ),
      focus: MzSliverFocus(arrowKeyTraversal: _arrowKeysTraverseFocus.value),
      reorder: _buildReorderConfig(),
      delegate: _rowsDelegate(
        _sampleNotifier.value.items,
        itemExtent: delegate == null && columns == null ? itemExtent : null,
      ),
      layout: columns != null
          ? MzMasonryLayout(
              gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
              ),
              mainAxisSpacing: spaced ? 12 : 4,
              crossAxisSpacing: spaced ? 12 : 4,
              padding: spaced
                  ? const EdgeInsets.symmetric(horizontal: 12, vertical: 16)
                  : EdgeInsets.zero,
            )
          : delegate != null
          ? MzGridLayout(
              gridDelegate: delegate,
              padding: spaced
                  ? const EdgeInsets.symmetric(horizontal: 12, vertical: 16)
                  : EdgeInsets.zero,
            )
          : MzListLayout(
              spacing: spaced ? 6 : 0,
              padding: spaced
                  ? const EdgeInsets.symmetric(horizontal: 12, vertical: 16)
                  : EdgeInsets.zero,
            ),
    );

    final scheme = Theme.of(context).colorScheme;
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: CustomScrollView(
        controller: _scrollController,
        reverse: _reverse.value,
        slivers: [
          // 1. SliverAppBar — pinned, expandable. Amber.
          SliverAppBar(
            // The lab's own app bar carries the back button.
            automaticallyImplyLeading: false,
            pinned: true,
            expandedHeight: 120,
            backgroundColor: Colors.amber,
            foregroundColor: Colors.black,
            title: const Text('1. SliverAppBar (pinned)'),
            flexibleSpace: const FlexibleSpaceBar(
              background: ColoredBox(color: Color(0xFFFFE082)),
            ),
          ),
          // 2. SliverGrid — a small grid that scrolls naturally,
          // verifying composition with Flutter's grid layout.
          SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              mainAxisExtent: 56,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
            ),
            delegate: SliverChildBuilderDelegate(
              (ctx, i) => Container(
                color: scheme.tertiaryContainer,
                alignment: Alignment.center,
                child: Text('2.${i + 1}'),
              ),
              childCount: 4,
            ),
          ),
          // 3. SliverPersistentHeader — a second pinned sibling to
          // confirm our pin chain stacks below the cumulative pinned
          // region (constraints.overlap = SliverAppBar.minExtent +
          // this header's minExtent).
          SliverPersistentHeader(
            pinned: true,
            delegate: _ColoredPersistentHeader(
              minExtent: 36,
              maxExtent: 36,
              color: scheme.primaryContainer,
              label: '3. SliverPersistentHeader (pinned)',
            ),
          ),
          // 4. SliverToBoxAdapter — a banner that scrolls naturally
          // and disappears under the pinned headers above.
          SliverToBoxAdapter(
            child: Container(
              height: 56,
              color: scheme.secondaryContainer,
              alignment: Alignment.center,
              child: const Text('4. SliverToBoxAdapter — scrolls naturally'),
            ),
          ),
          // 5. SliverPadding wrapping a marker — verifies padded
          // composition.
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            sliver: SliverToBoxAdapter(
              child: Container(
                height: 28,
                color: scheme.surfaceContainerHighest,
                alignment: Alignment.center,
                child: const Text('5. — start MzSliver —'),
              ),
            ),
          ),
          // 6. MzSliver — our sliver.
          mzList,
          // 7. SliverPadding (bottom gutter before the trailing list).
          const SliverPadding(padding: EdgeInsets.only(top: 8)),
          // 8. SliverList — 50 rows below MzSliver to verify the
          // renderer hands off cleanly to a long trailing sliver.
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (ctx, i) => Container(
                height: 40,
                color: i.isEven
                    ? scheme.surfaceContainerLow
                    : scheme.surfaceContainerHigh,
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text('8. SliverList row #$i (after MzSliver)'),
              ),
              childCount: 50,
            ),
          ),
          // 9. SliverToBoxAdapter — closing banner.
          SliverToBoxAdapter(
            child: Container(
              height: 64,
              color: scheme.tertiaryContainer,
              alignment: Alignment.center,
              child: const Text(
                '9. SliverToBoxAdapter — end of content',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
          // 10. SliverFillRemaining — fills leftover viewport when
          // content is shorter than the viewport. With this lab's
          // typical sample, content is taller so this sliver gets
          // paint extent 0. Still useful to verify it doesn't error
          // when extent is 0.
          SliverFillRemaining(
            hasScrollBody: false,
            child: Container(
              color: scheme.primaryContainer,
              alignment: Alignment.center,
              child: const Text(
                '10. SliverFillRemaining — only visible if content '
                'is shorter than viewport',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Body shell for [PinnedListLab].
///
/// Subscribes — via a single `Listenable.merge` — to every notifier the
/// body actually reads, then delegates to either [_PinnedListLabState.
/// _buildList] or [_PinnedListLabState._buildComposedWithSiblings]. The
/// merged listener fires only when one of those notifiers changes, so
/// the body rebuilds on any toggle that genuinely affects it — but the
/// surrounding Scaffold + AppBar (and unrelated toolbar icons) don't.
class _LabBody extends StatelessWidget {
  const _LabBody({required this.state});

  final _PinnedListLabState state;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        state._sampleNotifier,
        state._axis,
        state._reverse,
        state._layoutMode,
        state._spaced,
        state._composeWithSiblings,
        state._pinChainSlidesIntoSibling,
        state._itemExtentEnabled,
        state._arrowKeysTraverseFocus,
        state._animateLayout,
        // Reorder option changes (e.g. canDrag mode, source-visual,
        // proxy decorator) require rebuilding `MzReorderConfig` so the
        // sliver list picks up the new closures.
        state._reorderOpts,
      ]),
      builder: (_, __) {
        final isVertical = state._axis.value == Axis.vertical;
        return Align(
          alignment: Alignment.topCenter,
          // Vertical scroll: take the full window width so resizing
          // the window changes the responsive grid (visible column
          // count changes for `gridMaxExtent` / `gridSquare`).
          // Horizontal scroll: cap the cross-axis height; the
          // scrollable still needs a finite cross dimension.
          child: ConstrainedBox(
            constraints: isVertical
                ? const BoxConstraints()
                : const BoxConstraints(maxHeight: 540),
            child: state._composeWithSiblings.value && isVertical
                ? state._buildComposedWithSiblings()
                : state._buildList(),
          ),
        );
      },
    );
  }
}

/// Light-weight [SliverPersistentHeaderDelegate] used by the
/// composition demo — a fixed-extent coloured strip with a label.
class _ColoredPersistentHeader extends SliverPersistentHeaderDelegate {
  _ColoredPersistentHeader({
    required this.minExtent,
    required this.maxExtent,
    required this.color,
    required this.label,
  });

  @override
  final double minExtent;

  @override
  final double maxExtent;

  final Color color;
  final String label;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Container(
      color: color,
      alignment: Alignment.center,
      child: Text(label),
    );
  }

  @override
  bool shouldRebuild(covariant _ColoredPersistentHeader oldDelegate) {
    return color != oldDelegate.color ||
        label != oldDelegate.label ||
        minExtent != oldDelegate.minExtent ||
        maxExtent != oldDelegate.maxExtent;
  }
}

/// Compact AppBar Switch with an inline label. The Material `Switch`
/// alone is too tall and unlabeled for an AppBar; this wraps it.
/// Single-icon toggle for the AppBar — fills with the primary tint
/// when active so the on/off state is glanceable. One click flips.
class _ToolbarIconToggle extends StatelessWidget {
  const _ToolbarIconToggle({
    required this.tooltip,
    required this.icon,
    required this.value,
    required this.onChanged,
  });

  final String tooltip;
  final IconData icon;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      icon: Icon(icon, size: 20),
      visualDensity: VisualDensity.compact,
      style: ButtonStyle(
        backgroundColor: WidgetStatePropertyAll(
          value ? cs.primary.withValues(alpha: 0.18) : null,
        ),
        foregroundColor: WidgetStatePropertyAll(value ? cs.primary : null),
      ),
      onPressed: () => onChanged(!value),
    );
  }
}

class _Sample {
  const _Sample({required this.items, required this.totalPeople});
  final List<_LabRow> items;
  final int totalPeople;
}

/// One row of the lab: its id (the key of its widget), its kind (role and
/// group level) and its builder.
@immutable
class _LabRow {
  const _LabRow({required this.id, required this.kind, required this.builder});

  final String id;
  final MzSliverItemKind kind;
  final WidgetBuilder builder;
}

/// The lab's rows as a delegate: each row keyed by its id and found again
/// by it, so a reordered row keeps its element. A new row list is a new
/// `dataVersion`.
MzSliverChildDelegate _rowsDelegate(List<_LabRow> rows, {double? itemExtent}) =>
    keyedRows(
      itemCount: rows.length,
      // Rows declare it; headers measure.
      itemExtent: itemExtent,
      keyAt: (i) => rows[i].id,
      itemKindBuilder: (i) => rows[i].kind,
      itemBuilder: (context, i) => rows[i].builder(context),
      dataVersion: rows,
    );

/// Settings dialog for the demo's reorder feature. One control per
/// `MzReorderConfig` knob — flip a switch / pick from a dropdown
/// and the change applies live.
///
/// [options] is the same [ChangeNotifier] the lab body subscribes to.
/// Mutations through the setters on [_ReorderOptions] auto-notify both
/// the dialog (so the controls reflect the new value) and the lab body
/// (so `MzReorderConfig` is rebuilt for the sliver list).
class _ReorderSettingsDialog extends StatefulWidget {
  const _ReorderSettingsDialog({required this.options});

  final _ReorderOptions options;

  @override
  State<_ReorderSettingsDialog> createState() => _ReorderSettingsDialogState();
}

class _ReorderSettingsDialogState extends State<_ReorderSettingsDialog> {
  _ReorderOptions get _o => widget.options;

  @override
  void initState() {
    super.initState();
    _o.addListener(_onOptionsChanged);
  }

  @override
  void dispose() {
    _o.removeListener(_onOptionsChanged);
    super.dispose();
  }

  void _onOptionsChanged() {
    if (mounted) setState(() {});
  }

  /// Mutator wrapper kept for shape compatibility with the previous
  /// callback-style. The underlying setter on [_o] notifies listeners
  /// — the dialog and the lab body both react. The local `setState`
  /// here is redundant (the listener already fires) but cheap.
  void _set(VoidCallback mutator) {
    mutator();
  }

  Widget _enumDropdown<T extends Enum>({
    required String label,
    required T value,
    required List<T> items,
    required String Function(T) labelOf,
    required ValueChanged<T> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 140,
            child: Text(label, style: const TextStyle(fontSize: 13)),
          ),
          Expanded(
            child: DropdownButton<T>(
              value: value,
              isExpanded: true,
              isDense: true,
              items: [
                for (final i in items)
                  DropdownMenuItem<T>(value: i, child: Text(labelOf(i))),
              ],
              onChanged: (v) {
                if (v != null) onChanged(v);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _slider({
    required String label,
    required double value,
    required double min,
    required double max,
    required String Function(double) format,
    required ValueChanged<double> onChanged,
    int? divisions,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 140,
            child: Text(label, style: const TextStyle(fontSize: 13)),
          ),
          Expanded(
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              label: format(value),
              onChanged: onChanged,
            ),
          ),
          SizedBox(
            width: 64,
            child: Text(
              format(value),
              style: const TextStyle(fontSize: 12),
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final disabled = !_o.enabled;
    return AlertDialog(
      title: const Text('Reorder settings'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Enable reorder'),
                subtitle: const Text(
                  'Master switch — turns drag-and-drop on/off.',
                ),
                value: _o.enabled,
                onChanged: (v) => _set(() => _o.enabled = v),
              ),
              const Divider(),
              IgnorePointer(
                ignoring: disabled,
                child: Opacity(
                  opacity: disabled ? 0.4 : 1,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Long-press to pick up'),
                        subtitle: const Text(
                          'Long-press anywhere on a draggable item. '
                          'Drag handle (left icon) always works.',
                        ),
                        value: _o.longPressEnabled,
                        onChanged: (v) => _set(() => _o.longPressEnabled = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Displace during drag'),
                        subtitle: const Text(
                          'Make-room effect: in-between items shift '
                          'to clear space for the dragged item, '
                          'animated. Like Flutter ReorderableListView.',
                        ),
                        value: _o.displaceDuringDrag,
                        onChanged: (v) => _set(() => _o.displaceDuringDrag = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Kind rule (canDropTo: same kind)'),
                        subtitle: const Text(
                          'On, the lab keeps items among items and headers '
                          'among headers; off, any item takes any item.',
                        ),
                        value: _o.strictTypeMatching,
                        onChanged: (v) => _set(() => _o.strictTypeMatching = v),
                      ),
                      const Divider(),
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 4),
                        child: Text(
                          'Behaviour',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                      _enumDropdown<_CanDragMode>(
                        label: 'canDrag',
                        value: _o.canDrag,
                        items: _CanDragMode.values,
                        labelOf: (m) => m.label,
                        onChanged: (v) => _set(() => _o.canDrag = v),
                      ),
                      _enumDropdown<_CanDropMode>(
                        label: 'canDropTo',
                        value: _o.canDrop,
                        items: _CanDropMode.values,
                        labelOf: (m) => m.label,
                        onChanged: (v) => _set(() => _o.canDrop = v),
                      ),
                      const Divider(),
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 4),
                        child: Text(
                          'Visuals',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                      _enumDropdown<_SourceVisualMode>(
                        label: 'dragSource',
                        value: _o.sourceVisual,
                        items: _SourceVisualMode.values,
                        labelOf: (m) => m.label,
                        onChanged: (v) => _set(() => _o.sourceVisual = v),
                      ),
                      _enumDropdown<_ProxyMode>(
                        label: 'proxy',
                        value: _o.proxy,
                        items: _ProxyMode.values,
                        labelOf: (m) => m.label,
                        onChanged: (v) => _set(() => _o.proxy = v),
                      ),
                      _enumDropdown<_IndicatorMode>(
                        label: 'dropIndicator',
                        value: _o.indicator,
                        items: _IndicatorMode.values,
                        labelOf: (m) => m.label,
                        onChanged: (v) => _set(() => _o.indicator = v),
                      ),
                      const Divider(),
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 4),
                        child: Text(
                          'Tunables',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                      _slider(
                        label: 'pickup duration',
                        value: _o.pickupAnimationMs,
                        min: 0,
                        max: 500,
                        divisions: 25,
                        format: (v) => '${v.round()} ms',
                        onChanged: (v) => _set(() => _o.pickupAnimationMs = v),
                      ),
                      _slider(
                        label: 'displace duration',
                        value: _o.displaceAnimationMs,
                        min: 0,
                        max: 500,
                        divisions: 25,
                        format: (v) => '${v.round()} ms',
                        onChanged: (v) =>
                            _set(() => _o.displaceAnimationMs = v),
                      ),
                      _slider(
                        label: 'auto-scroll speed',
                        value: _o.autoScrollerVelocityScalar,
                        min: 10,
                        max: 200,
                        divisions: 19,
                        format: (v) => v.round().toString(),
                        onChanged: (v) =>
                            _set(() => _o.autoScrollerVelocityScalar = v),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

/// Returns the current `Axis` of the enclosing `Scrollable`, or
/// `Axis.vertical` if there isn't one. Used by item widgets to
/// choose their main-axis dimension (height vs width) and `Flex`
/// direction (`Row` vs `Column`) so they work cleanly in either
/// scroll axis. Calling this from inside an item's `build` registers
/// a dependency on the `Scrollable`, so toggling the demo's axis
/// switch rebuilds the item widgets correctly.
Axis _scrollAxisOf(BuildContext context) {
  final state = Scrollable.maybeOf(context);
  return state == null
      ? Axis.vertical
      : axisDirectionToAxis(state.axisDirection);
}

/// In horizontal mode, item widgets that were sized "thin and tall"
/// in vertical mode (e.g. a 40-px header) become "thin and wide" if
/// you reuse the height as a width — too narrow to fit the inner
/// chrome. Use a fixed comfortable width for the horizontal layout
/// so cells/buttons render readably.
const double _horizontalItemMainExtent = 220;

/// Main extent of a header or footer in horizontal scroll. Narrower than a
/// row: up to five of them pin at once (three section levels lead, two
/// footers trail), and at row width they would cover the whole viewport.
double _horizontalPinnedExtent(BuildContext context) =>
    (MediaQuery.sizeOf(context).width / 16).clamp(40.0, 120.0);

/// Focusable header used by region/country/city — checkbox + label
/// + 2 trailing icon buttons. The local checkbox state lets you
/// toggle and observe focus retention across scroll/virtualization.
class _HeaderRow extends StatefulWidget {
  const _HeaderRow({
    required this.label,
    required this.height,
    required this.background,
    required this.foreground,
    required this.fontSize,
    required this.fontWeight,
    this.indent = 16,
  });

  final String label;
  final double height;
  final Color background;
  final Color foreground;
  final double fontSize;
  final FontWeight fontWeight;
  final double indent;

  @override
  State<_HeaderRow> createState() => _HeaderRowState();
}

class _HeaderRowState extends State<_HeaderRow> {
  bool _checked = false;

  @override
  Widget build(BuildContext context) {
    final isHorizontal = _scrollAxisOf(context) == Axis.horizontal;
    return Container(
      // Bind the *main-axis* dimension. In vertical scroll the item's
      // main axis is height (the row's thin dimension); in horizontal
      // it's width (the column's thin dimension). The cross axis is
      // bounded by the viewport, so we leave it null.
      width: isHorizontal ? _horizontalPinnedExtent(context) : null,
      height: isHorizontal ? null : widget.height,
      color: widget.background,
      padding: isHorizontal
          ? EdgeInsets.only(top: widget.indent.clamp(0, 16), bottom: 4)
          : EdgeInsets.only(left: widget.indent, right: 4),
      child: Flex(
        // Direction is the item's *cross axis* — children stack across
        // the dimension that's bounded by the viewport. Vertical
        // scroll → row of horizontally-laid-out children; horizontal
        // scroll → column.
        direction: isHorizontal ? Axis.vertical : Axis.horizontal,
        children: [
          Checkbox(
            value: _checked,
            onChanged: (v) => setState(() => _checked = v ?? false),
            semanticLabel: 'Select ${widget.label}',
            visualDensity: VisualDensity.compact,
            activeColor: widget.foreground,
            checkColor: widget.background,
            side: BorderSide(color: widget.foreground, width: 1.5),
          ),
          SizedBox(width: isHorizontal ? 0 : 8, height: isHorizontal ? 4 : 0),
          Expanded(
            child: Text(
              widget.label,
              overflow: TextOverflow.ellipsis,
              textAlign: isHorizontal ? TextAlign.center : TextAlign.start,
              style: TextStyle(
                color: widget.foreground,
                fontSize: widget.fontSize,
                fontWeight: widget.fontWeight,
                letterSpacing: 0.2,
              ),
            ),
          ),
          IconButton(
            icon: Icon(Icons.edit_outlined, size: 18, color: widget.foreground),
            visualDensity: VisualDensity.compact,
            tooltip: 'Edit ${widget.label}',
            onPressed: () {},
          ),
          IconButton(
            icon: Icon(Icons.more_vert, size: 18, color: widget.foreground),
            visualDensity: VisualDensity.compact,
            tooltip: 'More for ${widget.label}',
            onPressed: () {},
          ),
        ],
      ),
    );
  }
}

class _RegionHeader extends StatelessWidget {
  const _RegionHeader({required this.name, this.indent});
  final String name;

  /// Override for the row's inner left-padding. `null` ⇒ widget default
  /// (matches the list-mode visuals). Set to a small value in tree mode
  /// where the surrounding `_TreeFrame` already supplies the depth-based
  /// indent — without an override the two would stack.
  final double? indent;

  @override
  Widget build(BuildContext context) => _HeaderRow(
    label: name,
    height: 64,
    background: Colors.indigo.shade700,
    foreground: Colors.white,
    fontSize: 18,
    fontWeight: FontWeight.w800,
    indent: indent ?? 16,
  );
}

class _CountryHeader extends StatelessWidget {
  const _CountryHeader({required this.name, this.indent});
  final String name;

  /// {@macro pinned_list_lab.tree_indent_override}
  final double? indent;

  @override
  Widget build(BuildContext context) => _HeaderRow(
    label: name,
    height: 56,
    background: Colors.indigo.shade300,
    foreground: Colors.white,
    fontSize: 14,
    fontWeight: FontWeight.w700,
    indent: indent ?? 24,
  );
}

bool _isDark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

/// The city band's fill: pale in light mode, deep indigo in dark mode so
/// the innermost band does not glare against the dark list.
Color _cityBackground(BuildContext context) =>
    _isDark(context) ? Colors.indigo.shade800 : Colors.indigo.shade50;

/// Text and icon colour on the city band.
Color _cityForeground(BuildContext context) =>
    _isDark(context) ? Colors.indigo.shade50 : Colors.indigo.shade900;

class _CityHeader extends StatelessWidget {
  const _CityHeader({required this.name, required this.count, this.indent});
  final String name;
  final int count;

  /// {@macro pinned_list_lab.tree_indent_override}
  final double? indent;

  @override
  Widget build(BuildContext context) => _HeaderRow(
    label: '$name  ·  $count',
    height: 48,
    background: _isDark(context)
        ? Colors.indigo.shade600
        : Colors.indigo.shade100,
    foreground: _cityForeground(context),
    fontSize: 13,
    fontWeight: FontWeight.w600,
    indent: indent ?? 36,
  );
}

/// Per-item mutable state lifted out of the cell widget.
///
/// Holds the checkbox value and the three field controllers, keyed by
/// item id. Lazy: notifiers / controllers are created on first access
/// and never destroyed until the store itself disposes — so a cell
/// that scrolls off-screen, then a layout-mode flip remounts it,
/// finds its prior state intact without ever paying the
/// `TextEditingController` / `ValueNotifier` allocation cost a second
/// time.
///
/// **Why this exists.** With state on the cell's own `State`, each
/// mount paid for:
///   * `_PersonRowState` allocation + `initState` run.
///   * Three `TextEditingController` allocations on first edit-field
///     paint.
/// Multiplied by ~70 newly-mounted cells in a dense grid swap, that
/// dominated the 250 ms presentation delay observed in Chrome traces.
/// Moving state into the store makes `_PersonRow` `StatelessWidget`
/// — mount cost drops to the widget tree only (no State, no
/// controllers re-allocated).
class _PersonStore extends ChangeNotifier {
  final Map<String, ValueNotifier<bool>> _checked = {};
  final Map<String, TextEditingController> _controllers = {};

  /// Per-item checked-state notifier. Created on first access. Subscribe
  /// with [ValueListenableBuilder] so only the leaf Checkbox rebuilds
  /// when the value changes.
  ValueNotifier<bool> checkedNotifier(String itemId) =>
      _checked.putIfAbsent(itemId, () => ValueNotifier<bool>(false));

  /// Per-item, per-field `TextEditingController`. Created on first
  /// access — survives unmount / remount cycles so typed text doesn't
  /// vanish when a cell scrolls off-screen or the layout flips between
  /// list (shows fields) and grid (hides fields).
  TextEditingController controllerFor(String itemId, int fieldNum) =>
      _controllers.putIfAbsent('$itemId/f$fieldNum', TextEditingController.new);

  @override
  void dispose() {
    for (final n in _checked.values) {
      n.dispose();
    }
    for (final c in _controllers.values) {
      c.dispose();
    }
    _checked.clear();
    _controllers.clear();
    super.dispose();
  }
}

/// `InheritedTheme` exposing the lab's [_PersonStore] to descendant
/// cell builders without an explicit prop drill.
///
/// Extends [InheritedTheme] (not the plain [InheritedWidget]) so the
/// reorder system's `InheritedTheme.captureAll` picks it up when
/// building the drag proxy in the [Overlay]. Without that, a dragged
/// `_PersonRow` re-built in the overlay subtree wouldn't find the
/// store and would assert on lookup.
class _PersonStoreScope extends InheritedTheme {
  const _PersonStoreScope({required this.store, required super.child});

  final _PersonStore store;

  static _PersonStore of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_PersonStoreScope>();
    assert(scope != null, '_PersonStoreScope.of: no scope in context');
    return scope!.store;
  }

  @override
  bool updateShouldNotify(_PersonStoreScope old) =>
      !identical(store, old.store);

  @override
  Widget wrap(BuildContext context, Widget child) =>
      _PersonStoreScope(store: store, child: child);
}

/// Focusable row — checkbox + name + 3 text fields + 2 icon buttons.
/// Tab order follows insertion order, so a single Tab walks the
/// whole row left-to-right; Shift-Tab walks back. Items get
/// virtualised, so scrolling rows in/out of the cache zone exercises
/// focus restoration across rebuild boundaries.
///
/// **Constraint-driven layout.** The widget chooses tile vs full-row
/// from its incoming layout constraints, not from a constructor
/// `isGrid` flag. This lets the parent flip layout modes without
/// regenerating the item list — `MzSliver` just hands the cell a
/// different `BoxConstraints` and the existing element stays alive.
///
/// **Stateless cell.** Per-row mutable state (checked value, field
/// text) lives in [_PersonStore], keyed by [itemId]. The widget itself
/// owns no `State` — mounting a fresh cell into the viewport (the
/// layout-swap mount-storm path) costs only the widget-tree
/// construction, not `State` allocation or `TextEditingController`
/// allocation. Stays alive across mount/unmount via the store; survives
/// scroll-induced unmount via [AutomaticKeepAlive] on the item.

/// Debug-only `_PersonRow.build()` invocation counter. Tests inspect
/// this to confirm a layout-mode flip doesn't cascade-rebuild every
/// mounted row. Read + reset via [debugPersonRowBuildCount] +
/// [debugResetPersonRowBuildCount].
int _debugPersonRowBuildCount = 0;

/// Diagnostic accessor — total `_PersonRow.build()` invocations since
/// the last reset.
int debugPersonRowBuildCount() => _debugPersonRowBuildCount;

/// Resets the [debugPersonRowBuildCount] counter.
void debugResetPersonRowBuildCount() => _debugPersonRowBuildCount = 0;

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.itemId,
    required this.name,
    required this.city,
    required this.axis,
  });

  /// Stable per-item identifier. Used as the key for this row's entry
  /// in [_PersonStore] — checked value, field controllers — so state
  /// survives mount / unmount / layout-swap cycles.
  final String itemId;

  final String name;
  final String city;

  /// Scroll axis from the parent state — passed by constructor so the
  /// build() doesn't need `Scrollable.maybeOf(context)`. Registering
  /// every cell as an inherited dependency of the Scrollable causes
  /// any Scrollable-driven rebuild to dirty-mark every visible cell.
  final Axis axis;

  /// Cell width threshold below which the row collapses to the compact
  /// tile layout. List-mode rows are always wider than this; grid-mode
  /// cells are always narrower.
  static const double _tileBreakpoint = 280;

  @override
  Widget build(BuildContext context) {
    _debugPersonRowBuildCount++;
    // Pick the layout from the constraints handed down by
    // MzSliver. List-mode → full width (much > breakpoint) → full
    // row. Grid-mode → narrow cell → compact tile. Switching layout
    // modes just changes the constraints we receive; state in
    // `_PersonStore` persists across the transition, so any typed
    // text / checkbox value survives a list ↔ grid flip.
    final store = _PersonStoreScope.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = axis == Axis.horizontal;
        // A horizontal row stacks its fields down a column that needs
        // most of the viewport's height; grid and masonry cells get less.
        final cell = horizontal
            ? constraints.maxHeight < _tileBreakpoint
            : constraints.maxWidth.isFinite &&
                  constraints.maxWidth < _tileBreakpoint;
        if (cell) {
          final tile = _gridTile(context, store);
          return constraints.maxWidth.isFinite
              ? tile
              : SizedBox(width: _horizontalItemMainExtent, child: tile);
        }
        return _fullRow(
          context,
          store,
          isHorizontal: horizontal,
          // Phones and wide grid cells keep the fields and drop the
          // row actions.
          narrow:
              MediaQuery.sizeOf(context).width < 480 ||
              (!horizontal && constraints.maxWidth < 400),
        );
      },
    );
  }

  /// Subscribes ONLY the Checkbox to the per-item checked notifier.
  /// The rest of the row stays stable when the box flips.
  Widget _checkbox(_PersonStore store) {
    final notifier = store.checkedNotifier(itemId);
    return ValueListenableBuilder<bool>(
      valueListenable: notifier,
      builder: (_, value, __) => Checkbox(
        value: value,
        onChanged: (v) => notifier.value = v ?? false,
        semanticLabel: 'Select $name',
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  Widget _cell(_PersonStore store, int n, String hint) {
    return SizedBox(
      width: 64,
      child: EditableCell(
        controller: store.controllerFor(itemId, n),
        hint: hint,
      ),
    );
  }

  /// Compact tile for grid cells. Single row: drag handle + Checkbox
  /// + name + edit / delete. Drops the three inline TextFields — they
  /// don't fit cleanly in a narrow cell. Tap the edit IconButton to
  /// switch to a full editor (or open a detail page in a real app).
  Widget _gridTile(BuildContext context, _PersonStore store) {
    return LayoutBuilder(
      builder: (context, constraints) =>
          _gridTileRow(context, store, compact: constraints.maxWidth < 190),
    );
  }

  /// [compact] cells (square grids, spaced columns) leave out Delete so
  /// the name keeps some room.
  Widget _gridTileRow(
    BuildContext context,
    _PersonStore store, {
    required bool compact,
  }) {
    return Container(
      padding: const EdgeInsets.only(right: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          // Drag handle (immediate-pickup) for grid mode. Same widget
          // as the list-mode row — visible affordance + pointer-down
          // pickup. Long-press still works anywhere on the tile via
          // the item's reorder Listener.
          const MzDragHandle(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Icon(
                Icons.drag_indicator,
                size: 16,
                color: Color(0xFF9E9E9E),
              ),
            ),
          ),
          _checkbox(store),
          Expanded(
            child: Text(
              name,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.edit_outlined, size: 16),
            visualDensity: VisualDensity.compact,
            tooltip: 'Edit $name',
            onPressed: () {},
          ),
          if (!compact)
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 16),
              visualDensity: VisualDensity.compact,
              tooltip: 'Delete $name',
              onPressed: () {},
            ),
        ],
      ),
    );
  }

  /// Full row used in list mode (vertical or horizontal scroll). Has
  /// room for the three inline `EditableCell` text fields. The
  /// controllers backing those fields live in [_PersonStore] —
  /// allocated lazily on first access, kept alive across unmount /
  /// remount cycles.
  Widget _fullRow(
    BuildContext context,
    _PersonStore store, {
    required bool isHorizontal,
    required bool narrow,
  }) {
    final spacer = SizedBox(
      width: isHorizontal ? 0 : 4,
      height: isHorizontal ? 4 : 0,
    );
    return Container(
      width: isHorizontal ? _horizontalItemMainExtent : null,
      // Vertical: fixed 56-px row; horizontal: let the column size to
      // its children (cross-axis is bounded by the viewport).
      height: isHorizontal ? null : 56,
      padding: isHorizontal
          ? const EdgeInsets.fromLTRB(8, 8, 8, 8)
          : const EdgeInsets.only(left: 4, right: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
            width: 0.5,
          ),
        ),
      ),
      child: Flex(
        direction: isHorizontal ? Axis.vertical : Axis.horizontal,
        children: [
          // Drag handle for desktop reorder. No-op when the item is
          // not part of a `MzSliver(reorder:)` — the handle just
          // renders its child with no gesture wiring (see
          // `MzDragHandle.build` early-return when the scope is
          // missing).
          const MzDragHandle(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: Icon(
                Icons.drag_indicator,
                size: 18,
                color: Color(0xFF9E9E9E),
              ),
            ),
          ),
          _checkbox(store),
          SizedBox(width: isHorizontal ? 0 : 6, height: isHorizontal ? 4 : 0),
          // In horizontal mode the column has bounded height (viewport
          // cross axis), so `Expanded` works on the name. In vertical
          // mode the row has bounded width.
          Expanded(
            child: Text(
              name,
              overflow: TextOverflow.ellipsis,
              textAlign: isHorizontal ? TextAlign.center : TextAlign.start,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          _cell(store, 1, 'F1'),
          spacer,
          _cell(store, 2, 'F2'),
          spacer,
          _cell(store, 3, 'F3'),
          if (!narrow) ...[
            IconButton(
              icon: const Icon(Icons.edit_outlined, size: 18),
              visualDensity: VisualDensity.compact,
              tooltip: 'Edit $name',
              onPressed: () {},
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 18),
              visualDensity: VisualDensity.compact,
              tooltip: 'Delete $name',
              onPressed: () {},
            ),
          ],
        ],
      ),
    );
  }
}

class _RegionFooter extends StatelessWidget {
  const _RegionFooter({required this.name, this.indent});
  final String name;

  /// {@macro pinned_list_lab.tree_indent_override}
  final double? indent;

  @override
  Widget build(BuildContext context) {
    final isHorizontal = _scrollAxisOf(context) == Axis.horizontal;
    return Container(
      width: isHorizontal ? _horizontalPinnedExtent(context) : null,
      height: isHorizontal ? null : 40,
      color: Colors.indigo.shade900,
      padding: isHorizontal
          ? const EdgeInsets.fromLTRB(8, 8, 8, 8)
          : EdgeInsets.only(left: indent ?? 16, right: 4),
      child: Flex(
        direction: isHorizontal ? Axis.vertical : Axis.horizontal,
        children: [
          const Icon(Icons.flag, color: Colors.white, size: 14),
          SizedBox(width: isHorizontal ? 0 : 8, height: isHorizontal ? 4 : 0),
          Expanded(
            child: Text(
              'End of $name',
              overflow: TextOverflow.ellipsis,
              textAlign: isHorizontal ? TextAlign.center : TextAlign.start,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(
              Icons.summarize_outlined,
              size: 18,
              color: Colors.white,
            ),
            visualDensity: VisualDensity.compact,
            tooltip: '$name summary',
            onPressed: () {},
          ),
          IconButton(
            icon: const Icon(Icons.more_vert, size: 18, color: Colors.white),
            visualDensity: VisualDensity.compact,
            tooltip: 'More for $name',
            onPressed: () {},
          ),
        ],
      ),
    );
  }
}

class _CountryFooter extends StatelessWidget {
  const _CountryFooter({required this.name, this.indent});
  final String name;

  /// {@macro pinned_list_lab.tree_indent_override}
  final double? indent;

  @override
  Widget build(BuildContext context) {
    final isHorizontal = _scrollAxisOf(context) == Axis.horizontal;
    return Container(
      width: isHorizontal ? _horizontalPinnedExtent(context) : null,
      height: isHorizontal ? null : 36,
      color: Colors.indigo.shade400,
      padding: isHorizontal
          ? const EdgeInsets.fromLTRB(8, 8, 8, 8)
          : EdgeInsets.only(left: indent ?? 24, right: 4),
      child: Flex(
        direction: isHorizontal ? Axis.vertical : Axis.horizontal,
        children: [
          Expanded(
            child: Text(
              '$name · summary',
              overflow: TextOverflow.ellipsis,
              textAlign: isHorizontal ? TextAlign.center : TextAlign.start,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(
              Icons.download_outlined,
              size: 16,
              color: Colors.white,
            ),
            visualDensity: VisualDensity.compact,
            tooltip: 'Export $name',
            onPressed: () {},
          ),
        ],
      ),
    );
  }
}

class _CityFooter extends StatelessWidget {
  const _CityFooter({required this.count, this.indent});
  final int count;

  /// {@template pinned_list_lab.tree_indent_override}
  /// Override for the row's inner left-padding. `null` ⇒ widget default
  /// (matches list-mode visuals). Set to a small value in tree mode
  /// where the surrounding `_TreeFrame` already supplies the depth-based
  /// indent.
  /// {@endtemplate}
  final double? indent;

  @override
  Widget build(BuildContext context) {
    final isHorizontal = _scrollAxisOf(context) == Axis.horizontal;
    return Container(
      width: isHorizontal ? _horizontalPinnedExtent(context) : null,
      height: isHorizontal ? null : 32,
      color: _cityBackground(context),
      padding: isHorizontal
          ? const EdgeInsets.fromLTRB(8, 8, 8, 8)
          : EdgeInsets.only(left: indent ?? 36, right: 4),
      child: Flex(
        direction: isHorizontal ? Axis.vertical : Axis.horizontal,
        children: [
          Expanded(
            child: Text(
              '$count people',
              textAlign: isHorizontal ? TextAlign.center : TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: _cityForeground(context),
                fontSize: 11,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
          SizedBox(width: isHorizontal ? 0 : 4, height: isHorizontal ? 4 : 0),
          IconButton(
            icon: Icon(
              Icons.add_outlined,
              size: 16,
              color: _cityForeground(context),
            ),
            visualDensity: VisualDensity.compact,
            tooltip: 'Add member to this city',
            onPressed: () {},
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// Tree-mode chrome
// ============================================================================

/// Wraps an item's painted row with ancestor guide lines + per-level
/// indentation. Used in `_LayoutMode.tree` to render the same item
/// hierarchy as a tree without changing the renderer at all — the
/// frame is a pure layout decoration around the existing builders.
///
/// `depth` is the item's tree-depth (region=0, country=1, city=2,
/// item=3 in this demo). At `depth: 0` the frame is a no-op so it's
/// safe to wrap every item uniformly.
class _TreeFrame extends StatelessWidget {
  const _TreeFrame({required this.depth, required this.child});

  final int depth;
  final Widget child;

  /// Indent applied per depth level — also the spacing between
  /// consecutive ancestor guide lines.
  static const double _step = 18;

  /// Guide-line colour — kept light so it reads as scaffolding rather
  /// than content. Matches the demo's indigo palette.
  static const Color _guide = Color(0x33303F9F);

  @override
  Widget build(BuildContext context) {
    if (depth == 0) return child;
    // Indent across the scroll: rows in a vertical list, columns in a
    // horizontal one.
    final vertical = _scrollAxisOf(context) == Axis.vertical;
    return Flex(
      direction: vertical ? Axis.horizontal : Axis.vertical,
      children: [
        // One band per ancestor depth (0 .. depth-1). The guide is the
        // band's trailing border, so guides line up at step, 2·step …
        for (var d = 0; d < depth; d++)
          Container(
            width: vertical ? _step : null,
            height: vertical ? null : _step,
            decoration: BoxDecoration(
              border: vertical
                  ? const Border(right: BorderSide(color: _guide, width: 1))
                  : const Border(bottom: BorderSide(color: _guide, width: 1)),
            ),
          ),
        Expanded(child: child),
      ],
    );
  }
}

// ============================================================================
// Notes
// ============================================================================
//
// Capabilities that are working:
//
// * Axis direction — vertical / horizontal, both forward and reverse.
//   `_paintChild` handles all four via `applyGrowthDirectionToAxisDirection`.
//   The pinning vocabulary ("stackedTop", "stackedBottom") is
//   vertical-biased but the math operates on *main-axis* offsets, so
//   it works in either axis. The demo screen exposes `horiz` and
//   `reverse` toggles; item widgets in the lab read
//   `Scrollable.of(context).axisDirection` to flip their inner Flex
//   direction.
//
// Things deliberately deferred:
//
// * Cross-axis alignment. `childCrossAxisPosition` always returns 0
//   (children align to the leading cross-axis edge). RTL apps that
//   want trailing-edge alignment would need to factor `crossAxisExtent
//   - child.size.cross` into this method. Most app shells handle RTL
//   above the sliver via `Directionality` + a row mirror.
// * Reorder, drag-out-of-section. Out of scope here.
