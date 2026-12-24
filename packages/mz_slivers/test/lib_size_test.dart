// The size gates of lib/src, as mz_table's lib_size_test: a folder over
// its gate fails, and so does a lib/src folder with no gate, and so does
// all of lib (its barrel too) over [_libCap]. The gates count code lines
// ([codeLinesOf]: no blank line, no comment or doc comment and no import,
// export, or library directive; ruling A9-4, so a fix never pays for code by
// deleting docs). Each gate is its folder's code at audit 9 (767beb15f;
// the line gates of audit 8, 9c5997589, M4, had no spare); they only
// come down.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Each lib/src folder and its gate.
const _gates = <String, int>{
  // owner-approved 2026-11-27: 1M-row group expand flat (H9-7).
  // 2026-11-29 wave 2: data/ and layout/ lowered to their size after the
  // shrink hunt (w2-datalayout).
  // 2026-12-03 audit + dead-code ratchet: -35 under prior gate.
  // 2026-12-03 Bucket A polish: @internal pin-flag helpers on MzSliverIndex
  // (+28).
  // 2026-12-06 treeInfoOf / treeInfoBuilder (+5).
  // 2026-12-19 QA hardening: structureChanged section builders, top-level
  // footer sectionEndOf, uniformItems extent validation, non-header
  // sectionOf assert (+7).
  'data': 1137,
  // owner-approved 2026-11-27: 1M-row group expand flat (H9-7).
  // 2026-11-28 re-architecture: each folder lowered to its size after the
  // code moved by subject (item store and its interface to layout/, the
  // layout transition to render/, the reorder paint state to reorder/),
  // then data/ to its size after the test-only index runs went.
  // 2026-11-28 features as workers: the list's divider paint moved from
  // render/ into MzListLayout.paint (plus the MzSliverPaintContext it
  // paints with), and the drag's ghost and displacement paint from
  // render/ into the reorder paint worker; render/ lowered by more.
  // owner-approved 2026-11-29: +44 for the page append that keeps
  // measured rows in O(dropped + pinned) (keepRows).
  // 2026-12-03: MzInternalPaintContext + divider loose-header/spacing/padding/
  // section-card clipping (+44).
  // 2026-12-03 audit ratchet: -15 under prior gate.
  // 2026-12-03 Bucket A polish: readability & named constants (+25).
  // 2026-12-22 QA audit fixes: SLV-4 zero-plateau skip, SLV-5 custom grid
  // offsetsMonotonic, LEAD-2/LEAD-10 masonry column monotonicity & zero-gap
  // placement, SLV-7/PERF-5/PERF-8 lazy deferred masonry computeLayout &
  // geometric buffer growth (+192).
  'layout': 2277,
  // owner-approved 2026-11-27: spare-row deferral (H9-6).
  // Fix wave 2: down by MzSliverItemVisibility, _markVisible and the
  // visible-first fill (31 lines).
  // 2026-12-02: full pinned-band row clipping, nested push-off clipping,
  // includeHeader/includeFooter pinned section-decoration split (+98),
  // MzSectionDecoration.followsPin leading & trailing edge clamping (+146),
  // and section-decoration borderRadius/margin clipping (+39).
  // 2026-12-03: extreme QA fixes — overlap>paintExtent guard, followsPin
  // spacing clamps, reversed-axis corner radii & pinned-footer symmetry,
  // hit-test clip parity, divider card clip, pinned KeepAlive, pacing
  // visible anchor, lazy readMove clamp (+107).
  // 2026-12-03: sectionVisualForItem + section-inset drop indicators +
  // cross-section displaced ghost clipping (+85).
  // 2026-12-03: fling/fast-scroll section clipping fixes — empty/thin card
  // clip, pinnedHeaders/Footers section inclusion, cleared pinnedAwayFromNatural
  // on unpin, nested section clip intersection, skeleton clipping, row cull
  // before corner-clip allocation (+107), plus nested card ancestor clamping
  // & sectionSpacing header push-off boundary (+16), plus overall sliver
  // self-clipping (unpinned decorated/overlapped slivers, non-negative
  // overlap clamp) & dedicated pinned corner-clip layer handles (+26).
  // 2026-12-03 audit + dead-code ratchet: -62 under prior gate.
  // 2026-12-03 Bucket A polish: paintedItems unmodifiable view + section paint
  // readability (+69).
  // 2026-12-04 widgets-only refactor: offstage drag-proxy portal slot (+15).
  // 2026-12-05 Flutter 3.47+ semantics reparenting fix in detach/attach (+2).
  // 2026-12-06 MzTreeGuides render controller, hit-testing & paint integration
  // (+1020), sweep & alwaysGlowWhen (+90), gradient/anchor metadata (+16).
  // 2026-12-07 0.2.1 audit fixes: shader caching/disposal, scroll hover
  // tracking, hitTest priority & multi-touch, offscreen glow pause, reversed
  // axes, zero-alloc row input (+371).
  // 2026-12-07 real-world scenario fixes: deferred hover-exit callback
  // (avoid setState-during-build), activeIndex/conditional glow bounds &
  // empty-list ticker stop, data-before-treeGuides ordering (+27).
  // 2026-12-10 maxAnimatedViewports viewport teleport-then-animate (+7).
  // 2026-12-19 QA hardening: visibleRange empty-band check, zero-extent paint
  // & read caps, revealItem release guards & animation safety (including
  // !hasPixels completion), layoutTransition pre-start cancel, treeGuides OOB
  // tap/hover guard (+29).
  // 2026-12-19 disposal hardening: RenderMzSliver.dispose drops direct children
  // so externally retained child RenderObjects cannot retain the sliver (+6).
  // 2026-12-19 root-level lazy semantics injection: RenderMzSliver
  // describeSemanticsConfiguration & MzLazySemanticsMixin (+34).
  // 2026-12-20 Wave E Defect #1: Flutter 3.47 scroll-semantics child transform
  // invalidation on RenderMzSliver (+3).
  // 2026-12-20 Wave F1: wire RenderMzSliver to MzSemanticsResolver.applyTo
  // (-2).
  // 2026-12-20 Wave I1: exclude non-pinned rows completely occluded behind
  // active sticky headers/footers & overlap in visitChildrenForSemantics (+21).
  // 2026-12-22 Wave 3a SRP: MzMountPacing.skeleton dual-skeleton assert (+4).
  // 2026-12-22 QA audit fixes: SLV-1 deferred scroll-end relayout, SLV-2
  // _fillUncovered change tracking, SLV-3 same-index re-estimate anchor,
  // SLV-4 zero-plateau skipping & probe pruning, SLV-6 stale pre-jump anchor
  // discard, SLV-9 reduced-motion glow, TIN-23 -1 pin-depth init, TEN-14
  // declared-extent running-mean drift, OLD-v lazy flat-list extents (+195).
  'render': 6824,
  // 2026-12-03: extreme QA fixes — enabled toggle wiring, 1D return-to-home,
  // non-draggable handle guard, section/reverse drop landing, RTL proxy,
  // mid-drag viewport/config resync, directional semantics, z-order (+83).
  // 2026-12-03: spring-loaded onDropIntoHover + section-matched proxy/ghost
  // geometry & surface fill + release-mode debugNeedsPaint guard (+162).
  // 2026-12-03 audit + dead-code ratchet: -74 under prior gate.
  // 2026-12-03 Bucket A polish: hidden-mode state preservation, copyWith, drag
  // cursor UX (+163).
  // 2026-12-04 widgets-only refactor: PhysicalModel/PhysicalShape proxy,
  // ancestor surface resolution, OverlayPortal drag proxy (+106).
  // 2026-12-19 QA hardening: mid-drag config/data/layout-swap crash fixes,
  // _onDragStart exception cleanup (including null session), GlobalKey
  // reparent safety, onReorderEnd finally, semanticIndex order,
  // keptAlive/layoutDeferred filtering, drop-indicator repaint, followDragSet
  // & pinned z-order, MzReorderConfig ==/hashCode, indicator/drop guards
  // (+169).
  // 2026-12-19 API hardening: sentinel nullable-clearing MzReorderConfig
  // copyWith (+5) & _followRows reentrant readItems fix (-1).
  // 2026-12-19 root-level lazy semantics injection: MzDragHandle /
  // MzOverlayDragHandle semantics, itemKeyOf & live index listeners (+160).
  // 2026-12-20 Wave F1: wire MzDragHandle to MzSemanticsResolver.applyTo
  // (+1 actual, ratcheted to 4925).
  // 2026-12-22 QA audit fixes: SLV-10 bounded far masonry preview backtrack &
  // sentinel dedup (+14).
  'reorder': 4939,
  // Fix wave 2: MzSliver.visibleFirst and its next-frame fill deleted (20).
  // 2026-12-02: MzSliverPinning.clipRows defaults to true (+7) +
  // MzSectionDecoration.followsPin (+10) + clipBehavior (+10).
  // 2026-12-03: extreme QA fixes — unkeyed revision rebuild, extent-easing
  // shrink clamp, intra-item vertical focus, nested scrollable reveal,
  // cross-scope focus moves, backward hand-off scan (+59).
  // 2026-12-03 audit + dead-code ratchet: -96 under prior gate.
  // 2026-12-03 Bucket A polish: revisionBuilder, 4x copyWith, flat SDK
  // debugFillProperties (+213).
  // 2026-12-04 widgets-only refactor: mount drag-proxy OverlayPortal (+36).
  // 2026-12-06 MzTreeGuides, MzTreeItemInfo, MzTreeGuideHighlight & MzSliver
  // wiring (+1922), rounded+dashed, in-line glow, gradients, paintDefault,
  // MzTreeGlowEffect path engine & MzTreeGlowEffectBuilder (+973).
  // 2026-12-07 0.2.1 audit fixes: MzTreeGuideRowInput/MzMutableTreeGuideInput,
  // reversed axes & horizontal elbow, clamped lerp, named asserts (+442).
  // 2026-12-10 maxAnimatedViewports on revealIndex & ensureVisible (+11).
  // 2026-12-19 QA hardening: _focusInLayout loop cap, inactive context/rect
  // guards, boundary arrow propagation, focusedLeaf/KeepAlive/handOff fixes,
  // masonry/in-item focus fixes, _ItemPool stale-key eviction, TickerMode
  // mid-drag cancel, treeGuides overshooting curve/shader leak/dash/NaN/
  // reversed-glow/traceOnHover/computeBranchBits fixes (+207).
  // 2026-12-19 API hardening: sentinel nullable-clearing copyWith on
  // MzTreeItemInfo, MzTreeGuideHighlight, MzTreeGuides, MzSliverFocus,
  // MzMountPacing, MzSliverItemReuse, MzSectionDecoration (+20).
  // 2026-12-19 root-level lazy semantics injection: MzSliverSemantics,
  // MzSliverSemanticsResolver, MzSliverSemanticTarget, MzLazySemanticsMixin &
  // MzSliver wiring (+651).
  // 2026-12-19 Flutter 3.47 identifier-only semantics dirty workaround (+11).
  // 2026-12-20 Wave E1: single-owner shared semantics engine
  // (MzSemanticsResolver<T> with {Object? identity},
  // mzMergeSemanticsProperties, mzApplySemanticsProperties,
  // MzLazySemanticsMixin, MzSemanticsAnnotation<T>,
  // MzSliverSemanticsAnnotation<T>) extracted beside sliver_semantics.dart
  // and shared with mz_table & collection_view (+361 net in widgets/, -579 in
  // mz_table).
  // 2026-12-20 Wave E Defect #1: MzLazySemanticsMixin scroll-semantics child
  // transform invalidation & RenderMzSliverSemanticsAnnotation hooks (+57).
  // 2026-12-20 Wave F1: MzSemanticsResolver.isIdentifierOnly & zero-allocation
  // applyTo fast path (+60).
  // 2026-12-20 tidy: folded single-file semantics/ bucket into widgets/ as
  // widgets/mz_semantics.dart (+988 actual, ratcheted to 8661; 0 net across
  // lib/).
  // 2026-12-20 Flutter Web 3.47.x GenericRole -> SemanticIncrementable
  // transition fix in MzLazySemanticsMixin (+25).
  // 2026-12-22 Wave 3a SRP: MzMountPacing.skeleton + MzTreeGuides.rail (+31).
  // 2026-12-22 QA audit fixes: sentinel dedup & SLV-8 build-time assert (-7).
  'widgets': 8710,
};

/// The code lines of all of lib, the barrel included.
// owner-approved 2026-11-27: 1M-row group expand flat (H9-7) and
// spare-row deferral (H9-6); 2026-11-28 re-architecture: lowered to its
// size (15,894 before); wave 2 lowered it with each folder (15,508 before),
// and by the 52 lines of visibleFirst and the item visibility.
// 2026-12-02: consolidation + QA Rounds 1-12 + API solidification updates +
// full pinned-band row clipping (+105) + MzSectionDecoration.followsPin &
// clipBehavior (+205).
// 2026-12-03: extreme QA pass (32 bugs across layout/render/reorder/widgets),
// plus spring-loaded hover expand & section-matched drag visuals (+247),
// plus fling/fast-scroll section clipping & nested card containment (+123),
// plus overall sliver self-clipping & dedicated pinned clip handles (+26).
// 2026-12-03 enterprise audit + Phase 4A dead-code removal ratchet across all
// 5 folders (-282 cap / -281 actual lines net).
// 2026-12-03 Bucket A API/SDK polish pass across all 5 folders (+498).
// 2026-12-04 0.1.1 widgets-only refactor (no flutter/material.dart, +157).
// 2026-12-05 Flutter 3.47+ semantics reparenting fix in detach/attach (+2).
// 2026-12-06 Zero-widget MzTreeGuides + pointer hit-testing + glow (+2947),
// rounded+dashed, paintDefault, MzTreeGlowEffect & effectBuilder (+1079).
// 2026-12-07 0.2.1 audit fixes across render/ and widgets/ (+813).
// 2026-12-07 real-world scenario P1 fixes in render/ (+27).
// 2026-12-10 maxAnimatedViewports on revealIndex & ensureVisible (+3).
// 2026-12-19 enterprise QA hardening pass across data/render/reorder/widgets
// (+422).
// 2026-12-19 API hardening: sentinel nullable-clearing copyWith across
// reorder/ and widgets/ (+25) & _followRows reentrant readItems fix (-1).
// 2026-12-19 disposal hardening: RenderMzSliver.dispose drops children (+6).
// 2026-12-19 root-level lazy SemanticsProperties injection across render/,
// reorder/, and widgets/ (+845).
// 2026-12-19 live Chrome QA fixes: MzItemPlaces stale grid _tiles clear (+3)
// and Flutter 3.47 identifier-only semantics dirty workaround (+11).
// 2026-12-20 Wave E1: unified shared semantics engine in widgets/mz_semantics.dart
// (MzSemanticsResolver<T> with {Object? identity}, MzSemanticsAnnotation<T>,
// MzSliverSemanticsAnnotation<T>) (+361 in mz_slivers, -579 in mz_table).
// 2026-12-20 Wave E Defect #1: Flutter 3.47 scroll-semantics child transform
// invalidation across MzLazySemanticsMixin, RenderMzSliver, and
// RenderMzSliverSemanticsAnnotation (+60 code lines, ratcheted to 23426).
// 2026-12-20 Wave F1: zero-allocation MzSemanticsResolver.applyTo fast path
// (+60 in widgets/, -2 in render/, +1 in reorder/; +59 net).
// 2026-12-20 Wave I1: sticky-header/footer semantics occlusion exclusion in
// RenderMzSliver (+21 in render/).
// 2026-12-20 Flutter Web 3.47.x GenericRole -> SemanticIncrementable
// transition fix in MzLazySemanticsMixin (+25 in widgets/).
// 2026-12-22 Wave 3a SRP: MzMountPacing.skeleton + MzTreeGuides.rail fix (+35).
// 2026-12-22 QA audit fixes: SLV-1..SLV-10, LEAD-2, LEAD-10, TIN-23, TEN-14,
// OLD-v, PERF-5/8 lazy masonry, sentinel dedup (+399).
const _libCap = 23945;

/// The code lines of [file]: lines that are not blank, not a comment (doc
/// comments included) and not part of an import, export, or library directive.
int codeLinesOf(File file) {
  var lines = 0;
  var directive = false;
  for (final line in file.readAsLinesSync()) {
    final text = line.trim();
    if (directive ||
        text.startsWith('import ') ||
        text.startsWith('export ') ||
        text == 'library;' ||
        text.startsWith('library ')) {
      directive = !text.endsWith(';');
    } else if (text.isNotEmpty && !text.startsWith('//')) {
      lines++;
    }
  }
  return lines;
}

int _linesOf(String folder) {
  var lines = 0;
  for (final file in Directory('lib/$folder').listSync(recursive: true)) {
    if (file is File && file.path.endsWith('.dart')) {
      lines += codeLinesOf(file);
    }
  }
  return lines;
}

void main() {
  test('every lib/src folder has a size gate', () {
    final folders = [
      for (final entry in Directory('lib/src').listSync())
        if (entry is Directory) entry.uri.pathSegments.reversed.skip(1).first,
    ];
    expect(folders.where((f) => !_gates.containsKey(f)), isEmpty);
  });

  for (final MapEntry(key: folder, value: gate) in _gates.entries) {
    test('$folder stays within its gate of $gate code lines', () {
      final lines = _linesOf('src/$folder');
      // ignore: avoid_print, the numbers are the result
      print('SIZE $folder: $lines of $gate');
      expect(lines, lessThanOrEqualTo(gate), reason: '$folder: $lines lines');
    });
  }

  test('all of lib stays within its cap of $_libCap code lines', () {
    final lines = _linesOf('');
    // ignore: avoid_print, the numbers are the result
    print('SIZE lib: $lines of $_libCap');
    expect(lines, lessThanOrEqualTo(_libCap), reason: 'lib: $lines lines');
  });
}
