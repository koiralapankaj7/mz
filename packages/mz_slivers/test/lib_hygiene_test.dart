// Fails when lib/ gains a frame workaround: a post-frame callback, a frame
// callback, a scheduler phase check or any other use of the
// SchedulerBinding, a microtask, a delayed future or timer, a Completer, an
// Expando, a WeakReference, a Ticker made outside a TickerProvider, or a
// mutable static or top-level variable, or a final one of a mutable type
// (state shared outside the widget and render trees). What is here already
// is listed below, each with the reason it stays; a new one needs a reason
// too, written next to it.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The patterns a frame workaround uses.
const _patterns = <String, String>{
  'addPostFrameCallback': r'\baddPostFrameCallback\b',
  'scheduleFrameCallback': r'\bscheduleFrameCallback\b',
  'addPersistentFrameCallback': r'\baddPersistentFrameCallback\b',
  'endOfFrame': r'\bendOfFrame\b',
  'schedulerPhase': r'\b[sS]chedulerPhase\b',
  // The scheduler is the frame's, not a list's: a list asks for work in a
  // frame through its own render objects (markNeedsLayout, markNeedsPaint)
  // and its State's tickers.
  'SchedulerBinding': r'\bSchedulerBinding\b',
  // A future a list hands out completes as Flutter's do: a reveal's when it
  // ends or is replaced, as a DrivenScrollActivity's `done`. Anything else
  // (a generation's latch, a wait for a later frame) needs a reason.
  'Completer': r'\bCompleter\s*(<[^>]*>)?\s*\(',
  'scheduleMicrotask': r'\bscheduleMicrotask\b',
  'Future.microtask': r'\bFuture\s*\.\s*microtask\b',
  'Future.delayed': r'\bFuture\s*(<[^>]*>)?\s*\.\s*delayed\b',
  'Timer': r'\bTimer\s*(\.\s*(run|periodic)\s*)?\(',
  'Expando': r'\bExpando\b',
  'WeakReference': r'\bWeakReference\b',
  // A ticker comes from the list's State (a TickerProvider), so it follows
  // the TickerMode at the list, as an AnimationController's does.
  'Ticker construction': r'(?<![\w.])Ticker\s*\(',
  // A ticker from a TickerProvider that only runs work in the next frame
  // is a frame callback as well: each needs a reason (an animation's
  // ticker, which runs every frame of the animation, is one).
  'createTicker': r'\bcreateTicker\s*\(',
  // A static field, or a variable at the top of a file, that is neither
  // const nor final (including function-typed variables such as
  // `int Function()? debugFoo;`).
  'mutable static':
      r'^(\s+static\s+|(?=[A-Za-z_]))(late\s+)?(?!const\b|final\b|late\b|'
      r'static\b|typedef\b|class\b|return\b|import\b|export\b|part\b|library\b)'
      r'[A-Za-z_][\w<>?,.\(\) ]*?\s+[a-zA-Z_]\w*\s*(=(?![=>])|;)',
  // A final static or top-level variable of a mutable type (a running
  // Stopwatch, a Paint, a growable collection): state shared outside the
  // widget and render trees as well, unless built unmodifiable or const.
  'mutable final static':
      r'^(\s+static\s+)?final\s+(Stopwatch|Paint|Map<|Set<|List<)[^=;]*='
      r'(?!\s*(List|Map|Set)\.unmodifiable|\s*const\b)',
};

/// What lib/ has of each pattern, per file, with the reason it stays.
const _allowed = <String, Map<String, (int, String)>>{
  // ---- Debug variables, as Flutter's debugPaintSizeEnabled: set by tests
  // and tools, read only outside release builds (mzSliverCounters).
  'lib/src/debug.dart': {
    'mutable static': (
      2,
      '1) debugMzSliverMountClock (debug-only test clock for mount pacing); '
          '2) debugMzSliverCounters (frame-cost counters, as '
          'debugProfileBuildsEnabled); both checked unset by '
          'debugAssertAllMzSliverVarsUnset',
    ),
  },
  // ---- Real, user-visible timers (not a frame wait).
  'lib/src/reorder/drag_engine.dart': {
    'Timer': (
      2,
      '1) a keyboard move is announced once moves pause, as Tooltip waits '
          'its showDuration; 2) spring-loaded onDropIntoHover dwells for '
          'MzReorderMotion.dropIntoHoverDuration before auto-expanding',
    ),
  },
  // ---- Tickers from the list's State (its TickerProvider).
  'lib/src/render/layout_transition.dart': {
    'createTicker': (
      2,
      "a layout transition's animation, made where it starts and when the "
          'vsync changes, as an AnimationController ticks its animation',
    ),
  },
  'lib/src/widgets/row_keeper.dart': {
    'createTicker': (
      2,
      'mount pacing spreads work over frames on purpose (the documented '
          'exception): off-screen relayouts, parked rows to release and '
          'placeholders to fill in wait for the next frame, which this '
          'ticker requests; made where it starts and when the vsync changes',
    ),
  },
  // ---- Flutter's own shapes.
  'lib/src/render/sliver_reveal.dart': {
    'addPostFrameCallback': (
      1,
      "a reveal's one step outside a layout (MzSliverReveal._afterFrame): "
          'the enclosing scroll views scroll after the frame in which the '
          "list's layout placed the item, as EditableText shows its caret "
          'on screen (_scheduleShowCaretOnScreen); a layout may move only '
          "its own viewport's offset (doc/design-decisions.md, Frame work "
          'outside a layout)',
    ),
    'SchedulerBinding': (
      1,
      'the post-frame step above, and ensureVisualUpdate for a reveal asked '
          'between frames, as a ScrollPosition that moves asks for a frame',
    ),
    'Completer': (
      1,
      "a reveal's future (MzSliverState.revealIndex): it completes when "
          'the reveal ends or a newer one replaces it, as '
          'DrivenScrollActivity completes its done future in dispose',
    ),
  },
  'lib/src/reorder/reorderable_item.dart': {
    'addPostFrameCallback': (
      1,
      'MzReorderSemanticActions notifies listeners after build completes so '
          'ancestor or sibling listeners that call setState never throw '
          'setState() called during build',
    ),
    'SchedulerBinding': (
      1,
      'the post-frame notification above for MzReorderSemanticActions',
    ),
  },
  'lib/src/render/scroll_anchoring.dart': {
    'addPostFrameCallback': (
      1,
      'MzScrollAnchoring._scrollEnded defers markNeedsLayout() when '
          'ScrollPosition.applyContentDimensions flips isScrollingNotifier '
          'to false inside RenderViewport.performLayout (SLV-1)',
    ),
    'schedulerPhase': (
      1,
      'checks SchedulerPhase.persistentCallbacks in release and debug builds '
          'to detect an active RenderViewport.performLayout pass (SLV-1)',
    ),
    'SchedulerBinding': (
      1,
      'defers the scroll-end relayout above for MzScrollAnchoring (SLV-1)',
    ),
  },
  'lib/src/render/tree_guides_painter.dart': {
    'addPostFrameCallback': (
      1,
      'MzSliverTreeGuidesController defers onGuideHover(null, null) when hover '
          'clears during update/data-change/detach so listeners calling '
          'setState never throw setState() called during build',
    ),
    'SchedulerBinding': (
      1,
      'the post-frame hover-exit notification above for '
          'MzSliverTreeGuidesController',
    ),
  },
};

/// [source] without comments, so that docs may name what code may not do.
String _code(String source) => source
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .split('\n')
    .map((line) {
      // A // outside a string starts a comment (lib/ has no // in a
      // string on a line that also uses a pattern).
      final at = line.indexOf('//');
      return at < 0 ? line : line.substring(0, at);
    })
    .join('\n');

void main() {
  test('lib/ has no frame workaround beyond the listed ones', () {
    final found = <String, Map<String, int>>{};
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final file in files) {
      final path = file.path.replaceAll(r'\', '/');
      final code = _code(file.readAsStringSync());
      for (final MapEntry(key: name, value: pattern) in _patterns.entries) {
        final count = RegExp(pattern, multiLine: true).allMatches(code).length;
        if (count > 0) (found[path] ??= {})[name] = count;
      }
    }
    final problems = <String>[
      for (final MapEntry(key: path, value: counts) in found.entries)
        for (final MapEntry(key: name, value: count) in counts.entries)
          if ((_allowed[path]?[name]?.$1 ?? 0) != count)
            '$path: $count × $name, allowed ${_allowed[path]?[name]?.$1 ?? 0}',
      for (final MapEntry(key: path, value: names) in _allowed.entries)
        for (final name in names.keys)
          if (found[path]?[name] == null)
            '$path: no $name any more; take it off the list',
    ];
    expect(problems, isEmpty);
  });

  test('every allowed entry has a reason', () {
    for (final names in _allowed.values) {
      for (final (count, reason) in names.values) {
        expect(count, greaterThan(0));
        expect(reason.trim(), isNotEmpty);
      }
    }
  });
}
