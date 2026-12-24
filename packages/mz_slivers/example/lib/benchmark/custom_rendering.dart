import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// Separately attributable original-renderer presentation workloads.
enum SliverBenchmarkProfile {
  /// Text rows with complete nested section geometry.
  plainList('plain-list'),

  /// Interactive rows modeled on the recovered heavy/editable-cell demos.
  richList('rich-list'),

  /// The same rich rows in the original grid layout.
  richGrid('rich-grid'),

  /// Rich rows with alternating known extents.
  richVariable('rich-variable'),

  /// [plainList] whose scroll phase drags the scrollbar thumb: every frame
  /// jumps far enough to replace the whole window.
  plainListThumb('plain-list-thumb'),

  /// [richList] with the thumb-drag scroll phase of [plainListThumb].
  richListThumb('rich-list-thumb'),

  /// [richListThumb] with the list's default mounting: no mount budget,
  /// placeholders or parking.
  richListThumbDefault('rich-list-thumb-default'),

  /// [richList] with the list's default mounting.
  richListDefault('rich-list-default'),

  /// [richListDefault] with `progressiveMounting`.
  richListProgressive('rich-list-progressive'),

  /// [richVariable] rows whose layout phase swaps between a list and a
  /// two-column masonry grid; reorder runs in both.
  richMasonry('rich-masonry'),

  /// [richList] with a 300 ms layout transition on every list/grid swap.
  richListAnimated('rich-list-animated');

  const SliverBenchmarkProfile(this.label);

  /// Stable browser-runner identifier.
  final String label;

  /// Whether the list uses its default mounting (no mount budget).
  bool get defaultMounting =>
      this == richListThumbDefault ||
      this == richListDefault ||
      this == richListProgressive;

  /// Whether the scroll phase is a scrollbar thumb drag.
  bool get thumbDrag =>
      this == plainListThumb ||
      this == richListThumb ||
      this == richListThumbDefault;

  /// Whether rows carry only a label and one editor.
  bool get plainRows => this == plainList || this == plainListThumb;
}

/// Direct caller-owned domain entity, without per-item layout wrappers.
final class BenchmarkEntity {
  /// Creates one editable source record.
  BenchmarkEntity(this.id);

  /// Immutable identity.
  final int id;

  /// Directly edited domain field.
  String note = 'initial';

  /// Bumped whenever the domain record changes.
  int revision = 0;
}

typedef _Position = ({
  String id,
  String? parent,
  int? row,
  MzSliverItemKind kind,
});

/// Full original custom-renderer workload; instrumentation is host-only.
final class SliverRenderingFixture {
  /// Injects actual mounted presentation and a completed-frame barrier.
  SliverRenderingFixture({
    required this.present,
    required this.frame,
    this.profile = SliverBenchmarkProfile.richList,
    this.mark,
    this.observe = true,
    this.payload,
    this.incremental = true,
  });

  /// Replaces the mounted host child and awaits its frame.
  final Future<void> Function(Widget) present;

  /// Advances a real frame, including animations.
  final Future<void> Function() frame;

  /// Independently recorded presentation variant.
  final SliverBenchmarkProfile profile;

  /// Browser user-timing marker emitter.
  final void Function(String)? mark;

  /// Diagnostic instrumentation-off control.
  final bool observe;

  /// Captured by actual data/reorder builders for lifecycle verification.
  final Object? payload;

  /// Applies expansion, same-section reorder and content revisions through
  /// the index edit API instead of re-projecting and re-compiling all items.
  /// `false` keeps the full re-projection path for comparison.
  final bool incremental;

  /// Mounted custom sliver key for weak ownership probes; its
  /// [MzSliverState] drives the reorder.
  final sliverKey = GlobalKey<MzSliverState>();

  /// The list's key, retained deliberately after host teardown.
  GlobalKey<MzSliverState> get controller => sliverKey;

  bool get _dragging => controller.currentState?.isDragging ?? false;

  /// Caller domain source; not stored in metadata items.
  final List<BenchmarkEntity> entities = List.generate(
    100000,
    BenchmarkEntity.new,
  );

  /// Actual mounted child states, bounded by viewport virtualization.
  final cells = <State>{};
  final _scroll = ScrollController();
  final _hostKey = GlobalKey<_HostState>();
  final GlobalKey<State<StatefulWidget>> _handleKey = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _paintKey = GlobalKey();
  final _phases = <String, int>{
    for (final name in [
      'scroll',
      'layout',
      'expansion',
      'reorder',
      'edit',
      'data',
    ])
      name: 0,
  };
  List<_Position> _positions = [];

  /// Current indexed source, released on disposal.
  MzSliverChildDelegate? data;

  bool _grid = false;
  bool _collapsed = false;
  bool _closed = false;
  bool _busy = false;
  bool _mounted = false;
  int _generation = 0;
  int _revision = 0;
  int _observed = 0;
  int _checksum = 0;
  int _lastPaint = 0;
  int _builds = 0;
  int _paintCalls = 0;
  int _dragStarts = 0;
  int _commits = 0;
  int _edits = 0;
  int _maxCells = 0;
  Map<String, Object?>? _teardown;

  double _extent(int row) =>
      (profile == SliverBenchmarkProfile.richVariable ||
              profile == SliverBenchmarkProfile.richMasonry) &&
          row.isOdd
      ? 84
      : 56;

  void _project() {
    final positions = <_Position>[];
    for (var start = 0; start < entities.length; start += 100) {
      final outer = 'section-$start';
      final inner = '$outer-inner';
      positions
        ..add((
          id: outer,
          parent: null,
          row: null,
          kind: const MzSliverItemKind.header(level: 0),
        ))
        ..add((
          id: inner,
          parent: outer,
          row: null,
          kind: const MzSliverItemKind.header(level: 1),
        ));
      if (!_collapsed || start != 0) {
        for (
          var row = start;
          row < start + 100 && row < entities.length;
          row++
        ) {
          positions.add((
            id: 'entity-${entities[row].id}',
            parent: inner,
            row: row,
            kind: MzSliverItemKind.item,
          ));
        }
      }
      positions
        ..add((
          id: '$inner-footer',
          parent: inner,
          row: null,
          kind: const MzSliverItemKind.footer(level: 1),
        ))
        ..add((
          id: '$outer-footer',
          parent: outer,
          row: null,
          kind: const MzSliverItemKind.footer(level: 0),
        ));
    }
    _positions = positions;
    _publish();
  }

  MzSliverChildDelegate _source() {
    final capturedPayload = payload;
    final positions = _positions;
    Map<String, int>? items;
    // Every row is keyed by its position id (see [_build]); the lookup
    // finds a moved row again.
    return MzSliverChildBuilderDelegate(
      childCount: positions.length,
      findChildIndexCallback: (key) {
        capturedPayload?.hashCode;
        if (key is! ValueKey<String>) return null;
        return (items ??= {
          for (var i = 0; i < positions.length; i++) positions[i].id: i,
        })[key.value];
      },
      itemKindBuilder: (i) => positions[i].kind,
      itemExtentBuilder: (i) => switch (positions[i].row) {
        final row? => _extent(row),
        null => 32,
      },
      builder: (context, i) {
        capturedPayload?.hashCode;
        return _build(context, i);
      },
      revisionBuilder: incremental ? _revisionAt : null,
      dataVersion: ++_revision,
    );
  }

  /// Everything a built row depends on: its entity revision, height and
  /// drag-handle key for items; the displayed generation for headers.
  Object _revisionAt(int i) => switch (_positions[i].row) {
    final row? => (
      entities[row].id,
      entities[row].revision,
      _extent(row),
      row == 0,
    ),
    null => _generation,
  };

  /// Same footprint and colour as the real row; shown until promoted.
  Widget _placeholder(BuildContext context, int i) {
    final row = _positions[i].row ?? 0;
    return SizedBox(
      height: _extent(row),
      child: ColoredBox(
        color: entities[row].id.isEven
            ? const Color(0xffedf4fa)
            : const Color(0xffe5eff8),
      ),
    );
  }

  /// Publishes the current positions, a new data version.
  void _publish() => data = _source();

  /// Collapses or expands the first section's rows.
  void _setCollapsed(bool collapsed) {
    if (_collapsed == collapsed) return;
    _collapsed = collapsed;
    if (!incremental) return _project();
    const start = 2;
    final rows = entities.length < 100 ? entities.length : 100;
    if (collapsed) {
      _positions.removeRange(start, start + rows);
    } else {
      final inner = _positions[1].id;
      _positions.insertAll(start, [
        for (var row = 0; row < rows; row++)
          (
            id: 'entity-${entities[row].id}',
            parent: inner,
            row: row,
            kind: MzSliverItemKind.item,
          ),
      ]);
    }
    _publish();
  }

  /// Moves one entity; same-section moves rotate the ids in place.
  void _moveEntity(int from, int to) {
    final source = _positions[from].row;
    final target = _positions[to.clamp(0, _positions.length - 1)].row;
    if (source == null || target == null) throw StateError('Non-item drop');
    final entity = entities.removeAt(source);
    entities.insert(target, entity);
    _commits++;
    final fromItem = from;
    final toItem = fromItem + (target - source);
    final sameSection =
        toItem >= 0 &&
        toItem < _positions.length &&
        _positions[toItem].row == target &&
        identical(_positions[fromItem].parent, _positions[toItem].parent);
    if (!incremental || !sameSection) return _project();
    // Rows stay positional; only the ids in the moved range rotate.
    final lo = fromItem < toItem ? fromItem : toItem;
    final hi = fromItem < toItem ? toItem : fromItem;
    for (var item = lo; item <= hi; item++) {
      final position = _positions[item];
      _positions[item] = (
        id: 'entity-${entities[position.row!].id}',
        parent: position.parent,
        row: position.row,
        kind: position.kind,
      );
    }
    _publish();
  }

  Widget _build(BuildContext context, int i) {
    _builds++;
    final position = _positions[i];
    if (position.row case final row?) {
      return _Cell(
        key: ValueKey(position.id),
        fixture: this,
        entity: entities[row],
        handleKey: row == 0 ? _handleKey : null,
        height: _extent(row),
      );
    }
    return SizedBox(
      key: ValueKey(position.id),
      height: 32,
      child: ColoredBox(
        color: position.kind.isHeader
            ? const Color(0xffc7d5ed)
            : const Color(0xffc8e1d6),
        child: Text('${position.id} / $_generation'),
      ),
    );
  }

  Widget _tree() {
    final capturedPayload = payload;
    final sliver = MzSliver(
      key: sliverKey,
      delegate: data!,
      layout: switch ((_grid, profile)) {
        (false, _) => const MzListLayout(),
        (true, SliverBenchmarkProfile.richMasonry) => const MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
          ),
        ),
        (true, _) => const MzGridLayout(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisExtent: 56,
          ),
        ),
      },
      focus: const MzSliverFocus(arrowKeyTraversal: true),
      pacing: MzMountPacing(
        chunkedMountBudget: incremental && !profile.defaultMounting ? 4 : null,
        mountTimeBudget: profile == SliverBenchmarkProfile.richListProgressive
            ? null
            : const Duration(milliseconds: 1),
        progressiveMounting:
            profile == SliverBenchmarkProfile.richListProgressive,
        placeholderBuilder: incremental ? _placeholder : null,
      ),
      layoutTransition: profile == SliverBenchmarkProfile.richListAnimated
          ? const AnimationStyle(duration: Duration(milliseconds: 300))
          : null,
      reorder: MzReorderConfig(
        canDrag: (i) => _positions[i].row != null,
        // Rows land among rows: the list has no kind rule of its own.
        canDropTo: (drop) => [
          drop.beforeIndex,
          drop.afterIndex,
        ].any((i) => i != null && _positions[i].row != null),
        onReorderStart: (_) {
          _dragStarts++;
        },
        onReorder: (drop) {
          capturedPayload?.hashCode;
          _moveEntity(drop.fromIndex, drop.toIndex);
          _hostKey.currentState!.refresh();
        },
      ),
    );
    return CustomScrollView(
      controller: _scroll,
      slivers: [
        if (observe)
          _PaintObserver(key: _paintKey, fixture: this, child: sliver)
        else
          sliver,
      ],
    );
  }

  final _theme = ThemeData(fontFamily: 'SliverBenchmarkRoboto');

  /// Application shell, built once; updates rebuild only the list host.
  Widget _app() => MaterialApp(
    theme: _theme,
    home: AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: Scaffold(
        body: _Host(key: _hostKey, fixture: this),
      ),
    ),
  );

  void _paint() {
    _paintCalls++;
    if (!observe || _generation == 0 || _lastPaint == _generation) return;
    _lastPaint = _generation;
    _observed++;
    _checksum += _generation;
  }

  Future<void> _refresh() async {
    _hostKey.currentState!.refresh();
    await frame();
  }

  /// Advances frames until [ready] holds; placeholders promote over a few
  /// frames under the mount budget, as they would before a user interacts.
  Future<void> _until(bool Function() ready, String what) async {
    for (var i = 0; i < 60 && !ready(); i++) {
      await frame();
    }
    if (!ready()) throw StateError('$what never became ready');
  }

  int _thumbDirection = 1;

  /// A scrollbar thumb drag: each frame moves the thumb a few pixels, which
  /// on a 100k-row list jumps far past the mounted window. Driven through a
  /// drag on the scroll position, as the scrollbar does.
  Future<void> _thumbDrag() async {
    final position = _scroll.position;
    final drag = position.drag(DragStartDetails(), () {});
    for (var i = 0; i < 8; i++) {
      final max = position.maxScrollExtent;
      var step = _thumbDirection * 25000.0;
      if (position.pixels + step < 0 || position.pixels + step > max) {
        _thumbDirection = -_thumbDirection;
        step = -step;
      }
      drag.update(
        DragUpdateDetails(
          globalPosition: Offset.zero,
          delta: Offset(0, -step),
          primaryDelta: -step,
        ),
      );
      await frame();
    }
    drag.end(DragEndDetails(primaryVelocity: 0));
    await _refresh();
  }

  Future<void> _drag() async {
    _setCollapsed(false);
    _scroll.jumpTo(0);
    await _refresh();
    // A focused editor that the expansion moved reveals itself (EditableText
    // shows its caret), and a scrollable ignores pointers while that
    // animation runs. Wait for it as a user would, then scroll back.
    await _until(
      () => !_scroll.position.isScrollingNotifier.value,
      'Scroll at rest',
    );
    if (_scroll.offset != 0) {
      _scroll.jumpTo(0);
      await _refresh();
    }
    await _until(() => _handleKey.currentContext != null, 'Drag handle');
    final box = _handleKey.currentContext!.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(box.size.center(Offset.zero));
    final pointer = 1000 + _generation;
    final binding = GestureBinding.instance
      ..handlePointerEvent(PointerDownEvent(pointer: pointer, position: origin))
      ..handlePointerEvent(
        PointerMoveEvent(
          pointer: pointer,
          position: origin + const Offset(0, 24),
          delta: const Offset(0, 24),
        ),
      );
    await frame();
    if (!_dragging) throw StateError('Real drag failed to start');
    binding.handlePointerEvent(
      PointerMoveEvent(
        pointer: pointer,
        position: origin + const Offset(0, 140),
        delta: const Offset(0, 116),
      ),
    );
    await frame();
    binding.handlePointerEvent(
      PointerUpEvent(pointer: pointer, position: origin + const Offset(0, 140)),
    );
    for (var i = 0; i < 40 && _dragging; i++) {
      await frame();
    }
    if (_dragging) throw StateError('Real drag did not finish');
  }

  /// Runs six repeating real actions; reports cumulative painted generations.
  Future<Map<String, Object?>> run(int updates) async {
    if (_closed || _busy) throw StateError('Rendering fixture closed or busy');
    if (updates < 1 || updates > 10000) {
      throw RangeError.range(updates, 1, 10000);
    }
    _busy = true;
    try {
      if (!_mounted) {
        _grid = profile == SliverBenchmarkProfile.richGrid;
        _project();
        await present(_app());
        _mounted = true;
      }
      for (var i = 0; i < updates; i++) {
        final generation = ++_generation;
        final phase = _phases.keys.elementAt((generation - 1) % 6);
        mark?.call('mz-sliver:${profile.label}:$generation:start');
        try {
          switch (phase) {
            case 'scroll' when profile.thumbDrag:
              await _thumbDrag();
            case 'scroll':
              _scroll.jumpTo(
                (_scroll.offset + 320).clamp(
                  0,
                  _scroll.position.maxScrollExtent,
                ),
              );
              await _refresh();
            case 'layout':
              _grid = !_grid;
              await _refresh();
            case 'expansion':
              _setCollapsed(!_collapsed);
              await _refresh();
            case 'reorder':
              await _drag();
            case 'edit':
              _scroll.jumpTo(0);
              await _refresh();
              // Row 1 is on screen at the top (the reorder phase expands the
              // first section); other registered cells may be parked
              // off-screen rows awaiting release.
              final target = entities[1];
              await _until(
                () => cells.whereType<_CellState>().any(
                  (cell) => identical(cell.widget.entity, target),
                ),
                'Editable cell',
              );
              final cell = cells.whereType<_CellState>().firstWhere(
                (cell) => identical(cell.widget.entity, target),
              )..edit('edited-$generation');
              _edits++;
              await frame();
              // A deferred editor takes focus once it has mounted.
              await _until(() => cell.focused, 'Editor focus');
            case 'data':
              entities[0]
                ..note = 'data-$generation'
                ..revision += 1;
              if (incremental) {
                _publish();
              } else {
                _project();
              }
              await _refresh();
          }
          // Paint the actual custom renderer after cached-child layout updates.
          sliverKey.currentContext!.findRenderObject()!.markNeedsPaint();
          await frame();
          if (observe && _lastPaint != generation) {
            throw StateError('Update not painted');
          }
          _phases[phase] = _phases[phase]! + 1;
        } finally {
          mark?.call('mz-sliver:${profile.label}:$generation:end');
        }
      }
      return {
        'workload': 'custom-sliver-rendering',
        'profile': profile.label,
        'entity_count': entities.length,
        'completed_frames': _generation,
        'observed_frame_updates': _observed,
        'last_painted_update': _lastPaint,
        'painted_update_checksum': _checksum,
        'phase_counters': Map<String, int>.of(_phases),
        for (final phase in _phases.entries)
          '${switch (phase.key) {
                'edit' => 'focus_edit',
                'data' => 'data_revision',
                final name => name,
              }}_updates':
              phase.value,
        'remaining_operations': 0,
        'builder_calls': _builds,
        'paint_calls': _paintCalls,
        'drag_starts': _dragStarts,
        'reorder_commits': _commits,
        'edits': _edits,
        'live_cells': cells.length,
        'max_live_cells': _maxCells,
      };
    } finally {
      _busy = false;
    }
  }

  /// Unmounts before disposal; releases callback source and geometry ownership.
  Future<Map<String, Object?>> dispose() async {
    if (_teardown case final result?) return result;
    if (_busy) throw StateError('Rendering fixture busy');
    _closed = true;
    await present(const SizedBox.shrink());
    await frame();
    // Flutter 3.47+ (flutter/flutter#182024) retains the last closed
    // TextInputConnection in TextInput._instance._lastConnection without
    // clearing it on close(), pinning the previous cycle's disposed
    // EditableTextState (and via AutofillGroup / FocusNode._ancestors, the
    // unmounted cycle tree). Overwrite that SDK singleton slot with a
    // stateless closed connection after teardown so weak probes measure
    // mz_slivers retention rather than Flutter's global slot.
    TextInput.attach(
      const _NoopTextInputClient(),
      const TextInputConfiguration(),
    ).close();
    await frame();
    final positions = _scroll.positions.length;
    final attached = controller.currentState != null;
    _scroll.dispose();
    data = null;
    _positions = [];
    entities.clear();
    return _teardown = {
      'live_cells': cells.length,
      'scroll_positions': positions,
      // The list's key takes no listeners.
      'listeners': 0,
      'controller_attached': attached,
    };
  }
}

class _Host extends StatefulWidget {
  const _Host({super.key, required this.fixture});
  final SliverRenderingFixture fixture;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  void refresh() => setState(() {});
  @override
  Widget build(BuildContext context) => widget.fixture._tree();
}

class _Cell extends StatefulWidget {
  const _Cell({
    super.key,
    required this.fixture,
    required this.entity,
    required this.height,
    this.handleKey,
  });
  final SliverRenderingFixture fixture;
  final BenchmarkEntity entity;
  final double height;
  final Key? handleKey;
  @override
  State<_Cell> createState() => _CellState();
}

class _CellState extends State<_Cell> {
  final List<TextEditingController> _texts = List.generate(
    3,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _focus = List.generate(3, (_) => FocusNode());
  bool _checked = false;
  @override
  void initState() {
    super.initState();
    widget.fixture.cells.add(this);
    widget.fixture._maxCells = widget.fixture._maxCells.clamp(
      widget.fixture.cells.length,
      100000,
    );
  }

  bool get focused => _focus[0].hasFocus;

  void edit(String text) {
    _focus[0].requestFocus();
    _texts[0].text = text;
    widget.entity.note = text;
  }

  @override
  void dispose() {
    widget.fixture.cells.remove(this);
    for (final text in _texts) {
      text.dispose();
    }
    for (final focus in _focus) {
      focus.dispose();
    }
    super.dispose();
  }

  Widget _editor(int i) => SizedBox(
    width: 52,
    child: TextField(
      controller: _texts[i],
      focusNode: _focus[i],
      onChanged: (value) => widget.entity.note = value,
      decoration: const InputDecoration(isDense: true),
    ),
  );

  @override
  Widget build(BuildContext context) => SizedBox(
    height: widget.height,
    child: ColoredBox(
      color: widget.entity.id.isEven
          ? const Color(0xffedf4fa)
          : const Color(0xffe5eff8),
      child: Row(
        children: [
          MzDragHandle(
            key: widget.handleKey,
            child: const SizedBox(
              width: 32,
              height: 40,
              child: Icon(Icons.drag_handle),
            ),
          ),
          Expanded(child: Text('Entity ${widget.entity.id}')),
          _editor(0),
          if (!widget.fixture.profile.plainRows) ...[
            Checkbox(
              value: _checked,
              onChanged: (value) => setState(() => _checked = value!),
            ),
            for (var i = 1; i < 3; i++) _editor(i),
            IconButton(onPressed: () {}, icon: const Icon(Icons.edit)),
          ],
        ],
      ),
    ),
  );
}

class _PaintObserver extends SingleChildRenderObjectWidget {
  const _PaintObserver({
    super.key,
    required this.fixture,
    required super.child,
  });
  final SliverRenderingFixture fixture;
  @override
  RenderObject createRenderObject(BuildContext context) => _PaintProbe(fixture);
}

class _PaintProbe extends RenderProxySliver {
  _PaintProbe(this.fixture);
  final SliverRenderingFixture fixture;
  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    fixture._paint();
  }
}

final class _NoopTextInputClient with TextInputClient {
  const _NoopTextInputClient();

  @override
  TextEditingValue? get currentTextEditingValue => null;

  @override
  AutofillScope? get currentAutofillScope => null;

  @override
  void updateEditingValue(TextEditingValue value) {}

  @override
  void performAction(TextInputAction action) {}

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void connectionClosed() {}
}
