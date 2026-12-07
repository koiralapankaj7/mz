import 'package:mz_sliver_example/pages/basics/item_api_page.dart';
import 'package:mz_sliver_example/pages/basics/list_layout_page.dart';
import 'package:mz_sliver_example/pages/basics/playground_page.dart';
import 'package:mz_sliver_example/pages/data/indexed_data_page.dart';
import 'package:mz_sliver_example/pages/data/tree_guides_page.dart';
import 'package:mz_sliver_example/pages/data/tree_page.dart';
import 'package:mz_sliver_example/pages/decoration/dividers_page.dart';
import 'package:mz_sliver_example/pages/decoration/section_background_page.dart';
import 'package:mz_sliver_example/pages/labs/pinned_lab_page.dart';
import 'package:mz_sliver_example/pages/layouts/custom_layout_page.dart';
import 'package:mz_sliver_example/pages/layouts/grid_layout_page.dart';
import 'package:mz_sliver_example/pages/layouts/layout_transition_page.dart';
import 'package:mz_sliver_example/pages/layouts/masonry_layout_page.dart';
import 'package:mz_sliver_example/pages/navigation/feed_page.dart';
import 'package:mz_sliver_example/pages/navigation/focus_page.dart';
import 'package:mz_sliver_example/pages/navigation/reveal_page.dart';
import 'package:mz_sliver_example/pages/performance/heavy_rows_page.dart';
import 'package:mz_sliver_example/pages/performance/large_data_page.dart';
import 'package:mz_sliver_example/pages/platform/accessibility_page.dart';
import 'package:mz_sliver_example/pages/platform/rtl_page.dart';
import 'package:mz_sliver_example/pages/platform/theming_page.dart';
import 'package:mz_sliver_example/pages/reorder/reorder_grid_page.dart';
import 'package:mz_sliver_example/pages/reorder/reorder_list_page.dart';
import 'package:mz_sliver_example/pages/sections/pinned_headers_page.dart';
import 'package:mz_sliver_example/pages/sections/sibling_slivers_page.dart';
import 'package:mz_sliver_example/pages/state/keep_alive_page.dart';
import 'package:mz_sliver_example/shell/gallery_page_spec.dart';

/// Every gallery page, in navigation order. `example/FEATURES.md` maps
/// each public feature to one of these ids.
final List<GalleryPageSpec> galleryPages = [
  GalleryPageSpec(
    id: 'playground',
    area: GalleryArea.basics,
    title: 'Feature playground',
    summary: 'All major mz_sliver features combined in one interactive screen',
    keywords: const [
      'playground',
      'kitchen sink',
      'MzSliver',
      'MzListLayout',
      'MzGridLayout',
      'MzMasonryLayout',
      'MzSectionDecoration',
      'MzReorderConfig',
      'MzSliverPinning',
      'MzSliverFocus',
    ],
    builder: (_) => const PlaygroundPage(),
  ),
  GalleryPageSpec(
    id: 'list',
    area: GalleryArea.basics,
    title: 'List layout',
    summary: 'Indexed data, measured / fixed / declared extents, axis',
    keywords: const [
      'MzSliver.builder',
      'MzListLayout',
      'itemExtent',
      'itemExtentBuilder',
    ],
    builder: (_) => const ListLayoutPage(),
  ),
  GalleryPageSpec(
    id: 'items',
    area: GalleryArea.basics,
    title: 'Row API',
    summary: 'Rows, headers, footers and groups: .list, .builder, kinds',
    keywords: const [
      'MzSliver.list',
      'MzSliverGroup',
      'MzSliverHeader',
      'MzSliverFooter',
      'MzSliverItemKind',
      'MzSliverChildDelegate',
    ],
    builder: (_) => const ItemApiPage(),
  ),
  GalleryPageSpec(
    id: 'grid',
    area: GalleryArea.layouts,
    title: 'Grid layout',
    summary: 'MzGridLayout with any SliverGridDelegate and sections',
    keywords: const ['MzGridLayout', 'gridDelegate'],
    builder: (_) => const GridLayoutPage(),
  ),
  GalleryPageSpec(
    id: 'masonry',
    area: GalleryArea.layouts,
    title: 'Masonry layout',
    summary: 'Staggered measured tiles, reflowing reorder',
    keywords: const ['MzMasonryLayout', 'estimatedItemExtent'],
    builder: (_) => const MasonryLayoutPage(),
  ),
  GalleryPageSpec(
    id: 'custom-layout',
    area: GalleryArea.layouts,
    title: 'Custom layout',
    summary: 'Subclass MzSliverLayout: spotlight and centred column',
    keywords: const [
      'MzSliverLayout',
      'MzItemLayoutSink',
      'MzItemExtentSource',
      'computeLayout',
    ],
    builder: (_) => const CustomLayoutPage(),
  ),
  GalleryPageSpec(
    id: 'layout-swap',
    area: GalleryArea.layouts,
    title: 'Layout swap & transition',
    summary: 'Swap layouts without rebuilding rows, animated',
    keywords: const ['layoutTransition', 'AnimationStyle'],
    builder: (_) => const LayoutTransitionPage(),
  ),
  GalleryPageSpec(
    id: 'dividers',
    area: GalleryArea.decoration,
    title: 'Dividers',
    summary: 'Painted MzSliverDivider: thickness, indents, colour',
    keywords: const ['MzSliverDivider', 'divider'],
    builder: (_) => const DividersPage(),
  ),
  GalleryPageSpec(
    id: 'section-backgrounds',
    area: GalleryArea.decoration,
    title: 'Section backgrounds',
    summary: 'Painted colour or decoration behind each (nested) section',
    keywords: const [
      'sectionDecoration',
      'MzSectionDecoration.builder',
      'MzSectionDecoration',
    ],
    builder: (_) => const SectionBackgroundPage(),
  ),
  GalleryPageSpec(
    id: 'pinned-headers',
    area: GalleryArea.sections,
    title: 'Pinned headers & footers',
    summary: 'Nested header chains, pinned footers, scroll-away headers',
    keywords: const [
      'itemKindBuilder',
      'MzSliverItemKind',
      'header chain',
      'footer',
    ],
    builder: (_) => const PinnedHeadersPage(),
  ),
  GalleryPageSpec(
    id: 'sibling-slivers',
    area: GalleryArea.sections,
    title: 'Sibling slivers',
    summary: 'Several lists in one scroll view, pin chain hand-off',
    keywords: const ['MzSliverPinning', 'MzPinRelease', 'SliverAppBar'],
    builder: (_) => const SiblingSliversPage(),
  ),
  GalleryPageSpec(
    id: 'indexed-data',
    area: GalleryArea.data,
    title: 'Indexed data & revisions',
    summary:
        'revisionBuilder reuse, dataVersion, findChildIndexCallback, '
        'findIndexByKey',
    keywords: const [
      'revisionBuilder',
      'dataVersion',
      'findChildIndexCallback',
      'MzSliverChildDelegate',
    ],
    builder: (_) => const IndexedDataPage(),
  ),
  GalleryPageSpec(
    id: 'tree',
    area: GalleryArea.data,
    title: 'Tree',
    summary: 'Expand / collapse edits, drop into folders, reveal',
    keywords: const ['onReorder', 'allowDropInto', 'tree'],
    builder: (_) => const TreePage(),
  ),
  GalleryPageSpec(
    id: 'tree-guides',
    area: GalleryArea.data,
    title: 'Tree & thread guides',
    summary: 'Paint-only tree, Reddit rails, X threads, custom Canvas & glow',
    keywords: const [
      'MzTreeGuides',
      'MzTreeItemInfo',
      'MzTreeGuideHighlight',
      'MzTreeGuidePainter',
      'onGuideTap',
      'onGuideHover',
      'repaint',
    ],
    builder: (_) => const TreeGuidesPage(),
  ),
  GalleryPageSpec(
    id: 'reveal',
    area: GalleryArea.navigation,
    title: 'Reveal & scroll to item',
    summary: 'revealIndex with alignment, ensureVisible',
    keywords: const ['revealIndex', 'ensureVisible', 'alignment', 'scroll to'],
    builder: (_) => const RevealPage(),
  ),
  GalleryPageSpec(
    id: 'focus',
    area: GalleryArea.navigation,
    title: 'Focus traversal',
    summary: 'Pin-aware Tab traversal, arrow keys',
    keywords: const ['MzSliverFocus', 'arrowKeyTraversal', 'focus', 'keyboard'],
    builder: (_) => const FocusPage(),
  ),
  GalleryPageSpec(
    id: 'feed',
    area: GalleryArea.navigation,
    title: 'Feed & scroll anchoring',
    summary: 'Insert above the viewport without moving content',
    keywords: const ['scrollAnchoring', 'chat', 'reverse'],
    builder: (_) => const FeedPage(),
  ),
  GalleryPageSpec(
    id: 'reorder-list',
    area: GalleryArea.reorder,
    title: 'Reorder: list',
    summary: 'Every MzReorderConfig option, list state, handles, proxy',
    keywords: const [
      'MzReorderConfig',
      'MzSliverState',
      'MzDragHandle',
      'MzDragHandle.longPress',
      'MzProxyDecorators',
      'MzDropIndicator',
      'MzDragSourceMode',
    ],
    builder: (_) => const ReorderListPage(),
  ),
  GalleryPageSpec(
    id: 'reorder-grid',
    area: GalleryArea.reorder,
    title: 'Reorder: grid & masonry',
    summary: 'Two-axis drag in grids, reflow in masonry',
    keywords: const ['MzHighlightDropIndicator', 'supportsTwoAxisReorder'],
    builder: (_) => const ReorderGridPage(),
  ),
  GalleryPageSpec(
    id: 'heavy-rows',
    area: GalleryArea.performance,
    title: 'Heavy rows & mount pacing',
    summary: 'progressiveMounting, chunkedMountBudget, placeholders',
    keywords: const [
      'progressiveMounting',
      'chunkedMountBudget',
      'mountTimeBudget',
      'placeholderBuilder',
    ],
    builder: (_) => const HeavyRowsPage(),
  ),
  GalleryPageSpec(
    id: 'large-data',
    area: GalleryArea.performance,
    title: 'Large data (100k)',
    summary: 'Stress test: compiled runs, thumb drags, wrapper flags',
    keywords: const [
      '100k',
      'stress',
      'addRepaintBoundaries',
      'addSemanticIndexes',
      'scrollbar',
    ],
    builder: (_) => const LargeDataPage(),
  ),
  GalleryPageSpec(
    id: 'keep-alive',
    area: GalleryArea.state,
    title: 'Keep-alive & row state',
    summary: 'addAutomaticKeepAlives and per-row state',
    keywords: const ['addAutomaticKeepAlives', 'AutomaticKeepAliveClientMixin'],
    builder: (_) => const KeepAlivePage(),
  ),
  GalleryPageSpec(
    id: 'rtl',
    area: GalleryArea.platform,
    title: 'Right-to-left',
    summary: 'Mirrored lists, grids, masonry and dividers',
    keywords: const ['RTL', 'Directionality'],
    builder: (_) => const RtlPage(),
  ),
  GalleryPageSpec(
    id: 'accessibility',
    area: GalleryArea.platform,
    title: 'Accessibility',
    summary: 'Semantic indexes, announcements, reorder without drag',
    keywords: const [
      'semantics',
      'semanticAnnouncementBuilder',
      'moveItem',
      'text scale',
    ],
    builder: (_) => const AccessibilityPage(),
  ),
  GalleryPageSpec(
    id: 'theming',
    area: GalleryArea.platform,
    title: 'Theming',
    summary: 'All colours from the app theme; seed and brightness',
    keywords: const ['theme', 'dark mode', 'colour'],
    builder: (_) => const ThemingPage(),
  ),
  GalleryPageSpec(
    id: 'pinned-lab',
    area: GalleryArea.labs,
    title: 'Pinned section lab',
    summary: 'The original ported lab with every option in one screen',
    keywords: const ['lab', 'stash', 'tree'],
    builder: (_) => const PinnedLabPage(),
  ),
];
