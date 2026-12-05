// Cost helpers ("pay only for what you use"): deterministic counters of
// what a widget tree costs, not timings. Not part of the package's tests.
// ignore_for_file: avoid_print

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The runtime type of [object] without type arguments.
String typeName(Object? object) {
  final name = object.runtimeType.toString();
  final at = name.indexOf('<');
  return at < 0 ? name : name.substring(0, at);
}

Map<String, int> _bump(Map<String, int> map, String key, [int by = 1]) =>
    map..[key] = (map[key] ?? 0) + by;

/// Elements in the tree under [root] (the whole tree when null), by widget
/// type.
Map<String, int> elementsByType({Element? root}) {
  final out = <String, int>{};
  void visit(Element element) {
    _bump(out, typeName(element.widget));
    element.visitChildren(visit);
  }

  if (root != null) {
    visit(root);
  } else {
    WidgetsBinding.instance.rootElement!.visitChildren(visit);
  }
  return out;
}

/// Render objects under [root] (every render view when null), by type.
Map<String, int> rendersByType({RenderObject? root}) {
  final out = <String, int>{};
  void visit(RenderObject object) {
    _bump(out, typeName(object));
    object.visitChildren(visit);
  }

  if (root != null) {
    visit(root);
  } else {
    for (final view in RendererBinding.instance.renderViews) {
      visit(view);
    }
  }
  return out;
}

int total(Map<String, int> map) => map.values.fold(0, (a, b) => a + b);

/// Focus nodes attached under the root scope, by debug label (or type).
Map<String, int> focusNodes() {
  final out = <String, int>{};
  for (final node in FocusManager.instance.rootScope.descendants) {
    _bump(out, node.debugLabel ?? typeName(node));
  }
  return out;
}

/// Mouse annotations in the render tree: [MouseTrackerAnnotation]s that
/// are valid for the tracker (hover regions), by render type.
Map<String, int> mouseRegions() {
  final out = <String, int>{};
  void visit(RenderObject object) {
    if (object is MouseTrackerAnnotation &&
        (object as MouseTrackerAnnotation).validForMouseTracker) {
      _bump(out, typeName(object));
    }
    object.visitChildren(visit);
  }

  for (final view in RendererBinding.instance.renderViews) {
    visit(view);
  }
  return out;
}

/// Semantics nodes in the tree (semantics must be on).
int semanticsNodes(WidgetTester tester) {
  var count = 0;
  bool visit(SemanticsNode node) {
    count++;
    node.visitChildren(visit);
    return true;
  }

  final owner = tester.binding.rootPipelineOwner;
  void walk(PipelineOwner owner) {
    final root = owner.semanticsOwner?.rootSemanticsNode;
    if (root != null) visit(root);
    owner.visitChildren(walk);
  }

  walk(owner);
  return count;
}

/// Objects created and disposed while recording, by runtime type, from the
/// framework's memory allocation events (debug builds): ChangeNotifiers
/// (with a listener, or ValueNotifier / FocusNode / ScrollController from
/// construction), GestureRecognizers, Tickers, AnimationControllers,
/// Elements, States, RenderObjects, Layers, Pictures, TextPainters...
class Allocations {
  final created = <String, int>{};
  final disposed = <String, int>{};

  /// Created objects by kind.
  final kinds = <String, Map<String, int>>{};

  static String kindOf(Object object) => switch (object) {
    FocusNode() => 'FocusNode',
    ScrollPosition() => 'ScrollPosition',
    ScrollController() => 'ScrollController',
    ChangeNotifier() => 'ChangeNotifier',
    GestureRecognizer() => 'GestureRecognizer',
    Ticker() => 'Ticker',
    AnimationController() => 'AnimationController',
    Element() => 'Element',
    State() => 'State',
    RenderObject() => 'RenderObject',
    Layer() => 'Layer',
    _ => 'other',
  };

  void _on(ObjectEvent event) {
    final name = typeName(event.object);
    switch (event) {
      case ObjectCreated():
        _bump(created, name);
        _bump(kinds.putIfAbsent(kindOf(event.object), () => {}), name);
      case ObjectDisposed():
        _bump(disposed, name);
    }
  }

  void start() => FlutterMemoryAllocations.instance.addListener(_on);
  void stop() => FlutterMemoryAllocations.instance.removeListener(_on);

  Future<T> record<T>(Future<T> Function() run) async {
    start();
    try {
      return await run();
    } finally {
      stop();
    }
  }

  /// Created objects of [kind], by type.
  Map<String, int> of(String kind) => kinds[kind] ?? const {};
}

/// Every picture recording while it runs, by render object type
/// ([typeName]): each paint the framework runs (`RenderObject.paint`),
/// whether the object's parent painted it or the pipeline repainted it
/// alone, as a repaint boundary whose parent stayed clean. A clean repaint
/// boundary its parent only composites again records nothing and is not
/// counted.
///
/// Read from the paint timeline the framework keeps for DevTools
/// ([debugProfilePaintsEnabled], collected by [FlutterTimeline]): the
/// blocks inside each paint phase. [debugOnProfilePaint] runs only in
/// `PaintingContext.paintChild`, so it never sees a repaint boundary that
/// paints alone.
class PaintRecordings {
  /// Recordings by render object type.
  final byType = <String, int>{};

  /// All recordings.
  int get total => byType.values.fold(0, (a, b) => a + b);

  /// Recordings of render objects of type [name].
  int of(String name) => byType[name] ?? 0;

  // Framework blocks outside a render object's paint are phase names
  // ("UPDATING COMPOSITING BITS", "PAINT (root)"); a paint block is a
  // runtime type.
  static final _type = RegExp(r'^[A-Za-z_$][\w$]*(<.*>)?$');

  /// Starts collecting.
  void start() {
    debugProfilePaintsEnabled = true;
    FlutterTimeline.debugCollectionEnabled = true;
  }

  /// Stops collecting and adds what was recorded since [start].
  void stop() {
    final blocks = FlutterTimeline.debugCollect().timedBlocks;
    FlutterTimeline.debugCollectionEnabled = false;
    debugProfilePaintsEnabled = false;
    // Blocks are listed as they finish: the ones a paint phase holds come
    // right before it, each started after it. A nested phase (a child
    // pipeline owner's) is inside its parent's; each block counts once.
    final counted = List<bool>.filled(blocks.length, false);
    for (var i = 0; i < blocks.length; i++) {
      final phase = blocks[i];
      if (!phase.name.startsWith('PAINT')) continue;
      for (var j = i - 1; j >= 0 && blocks[j].start >= phase.start; j--) {
        final name = blocks[j].name;
        if (counted[j] || name.startsWith('PAINT')) continue;
        counted[j] = true;
        if (name == name.toUpperCase() || !_type.hasMatch(name)) continue;
        final at = name.indexOf('<');
        _bump(byType, at < 0 ? name : name.substring(0, at));
      }
    }
  }

  /// Runs [run], counting its recordings.
  Future<T> record<T>(Future<T> Function() run) async {
    start();
    try {
      return await run();
    } finally {
      stop();
    }
  }
}

/// What one or more frames cost: widget rebuilds, render object layouts
/// and paints (every picture recording, [PaintRecordings]), by type.
class FrameWork {
  final builds = <String, int>{};
  final layouts = <String, int>{};
  final paints = <String, int>{};

  static final _laying = RegExp(r'^Laying out \([^)]*\) (\w+)');

  Future<void> record(Future<void> Function() run) async {
    final print = debugPrint;
    debugOnRebuildDirtyWidget = (element, _) =>
        _bump(builds, typeName(element.widget));
    debugPrintLayouts = true;
    debugPrint = (message, {wrapWidth}) {
      if (message == null) return;
      final match = _laying.firstMatch(message);
      if (match != null) _bump(layouts, match.group(1)!);
    };
    final recordings = PaintRecordings()..start();
    try {
      await run();
    } finally {
      recordings.stop();
      for (final MapEntry(:key, :value) in recordings.byType.entries) {
        _bump(paints, key, value);
      }
      debugOnRebuildDirtyWidget = null;
      debugPrintLayouts = false;
      debugPrint = print;
    }
  }
}

/// Sorted "name: count" lines of [map], biggest first, [limit] lines.
String table(Map<String, int> map, {int limit = 1000, String indent = '    '}) {
  final entries = map.entries.toList()
    ..sort(
      (a, b) => b.value != a.value
          ? b.value.compareTo(a.value)
          : a.key.compareTo(b.key),
    );
  return entries
      .take(limit)
      .map((e) => '$indent${e.key}: ${e.value}')
      .join('\n');
}

/// [a] minus [b], by key, keeping non-zero differences.
Map<String, int> diff(Map<String, int> a, Map<String, int> b) => {
  for (final key in {...a.keys, ...b.keys})
    if ((a[key] ?? 0) - (b[key] ?? 0) != 0) key: (a[key] ?? 0) - (b[key] ?? 0),
};

/// Whether a frame is scheduled and how many transient callbacks wait.
String idleState() =>
    'hasScheduledFrame=${SchedulerBinding.instance.hasScheduledFrame} '
    'transientCallbacks=${SchedulerBinding.instance.transientCallbackCount}';
