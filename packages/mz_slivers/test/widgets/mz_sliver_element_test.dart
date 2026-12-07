import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/reorder/reorderable_item.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';

import '../support/test_host.dart';
import '../support/test_rows.dart';

// ---- rebuild ----

Widget host(MzSliverChildDelegate data, {bool boundaries = true}) =>
    MaterialApp(
      home: Scaffold(
        body: CustomScrollView(
          slivers: [MzSliver(delegate: data, addRepaintBoundaries: boundaries)],
        ),
      ),
    );
MzSliverChildDelegate rows(List<String> ids) => testIndexed(
  itemCount: ids.length,
  idAt: (i) => ids[i],
  extentAt: (_) => 48,
  dataVersion: ids,
  itemBuilder: (_, i) => _RbEditor(id: ids[i]),
);

class _RbEditor extends StatefulWidget {
  const _RbEditor({required this.id, this.suffix = ''});
  final String id;
  final String suffix;
  @override
  State<_RbEditor> createState() => _RbEditorState();
}

class _RbEditorState extends State<_RbEditor> {
  late final controller = TextEditingController(text: widget.id);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: Row(
      children: [
        Text('${widget.id}${widget.suffix}'),
        Expanded(
          child: TextField(
            key: ValueKey('edit-${widget.id}'),
            controller: controller,
          ),
        ),
      ],
    ),
  );
}

Finder editor(String id) =>
    find.byWidgetPredicate((w) => w is _RbEditor && w.id == id);

// ---- parent rebuild ----

// A rebuild above the list (a setState that makes a new delegate with new
// builder closures) costs what it costs a SliverList: the rows on screen
// rebuild, and nothing reads the other rows, while the delegate holds its
// dataVersion. Without one every new delegate is read again (correct by
// default); a held version that hides a change of the rows on screen is
// reported in debug builds.

/// What the delegates' callbacks were asked since the last [reset].
class _Calls {
  int kinds = 0;
  int extents = 0;
  int lookups = 0;
  int builds = 0;

  void reset() => kinds = extents = lookups = builds = 0;
}

/// A list over [ids], as an app's build writes it: every closure new.
/// Row 0 and every row whose id is in [headers] are pinned headers.
class _Page extends StatefulWidget {
  const _Page({
    super.key,
    required this.ids,
    required this.calls,
    this.headers = const {},
    this.dataVersion,
    this.itemExtent = 40,
  });

  final List<String> ids;
  final Set<String> headers;
  final _Calls calls;
  final Object? dataVersion;
  final double? itemExtent;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  int tick = 0;

  void rebuild() => setState(() => tick++);

  @override
  Widget build(BuildContext context) {
    final ids = widget.ids;
    final calls = widget.calls;
    final positions = {for (var i = 0; i < ids.length; i++) ids[i]: i};
    return MaterialApp(
      home: Scaffold(
        body: CustomScrollView(
          slivers: [
            MzSliver.builder(
              itemCount: ids.length,
              dataVersion: widget.dataVersion,
              itemExtent: widget.itemExtent,
              itemKindBuilder: (i) {
                calls.kinds++;
                return widget.headers.contains(ids[i])
                    ? const MzSliverItemKind.header(level: 0)
                    : MzSliverItemKind.item;
              },
              itemBuilder: (context, i) {
                calls.builds++;
                return SizedBox(
                  key: ValueKey(ids[i]),
                  height: 40,
                  child: Text('${ids[i]} $tick'),
                );
              },
              findChildIndexCallback: (key) {
                calls.lookups++;
                return positions[(key as ValueKey<String>).value];
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ---- key remap ----

// Row identity after a data change (spec B.3, B.4): rows keyed by their
// built widgets follow their keys through `findChildIndexCallback`, rows of
// an `MzSliverIndex` edit chain follow the edit, and rows without keys (or
// without a callback) stay at their index, as in Flutter's lists.

Widget _krHost(
  MzSliverChildDelegate delegate, {
  MzSliverLayout layout = const MzListLayout(),
  ScrollController? controller,
}) => testHost(
  [MzSliver(delegate: delegate, layout: layout)],
  scaffold: true,
  controller: controller,
);

class _KrEditor extends StatefulWidget {
  const _KrEditor(this.id, this.disposed, {super.key});
  final String id;
  final List<String> disposed;
  @override
  State<_KrEditor> createState() => _KrEditorState();
}

class _KrEditorState extends State<_KrEditor> {
  late final controller = TextEditingController(text: widget.id);
  final focus = FocusNode();
  @override
  void dispose() {
    widget.disposed.add(widget.id);
    controller.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    key: ValueKey('editor-${widget.id}'),
    controller: controller,
    focusNode: focus,
  );
}

/// Rows over [ids] keyed `ValueKey(id)`, with a key lookup counting its
/// calls in [lookups] when [lookups] is given.
MzSliverChildBuilderDelegate _rows(
  List<String> ids, {
  required List<String> disposed,
  List<int>? lookups,
  Object? dataVersion,
  double? itemExtent = 48,
}) {
  final positions = {for (var i = 0; i < ids.length; i++) ids[i]: i};
  return MzSliverChildBuilderDelegate(
    childCount: ids.length,
    itemExtent: itemExtent,
    dataVersion: dataVersion,
    builder: (_, i) =>
        _KrEditor(ids[i], disposed, key: ValueKey<String>(ids[i])),
    findChildIndexCallback: lookups == null
        ? null
        : (key) {
            lookups[0]++;
            return positions[(key as ValueKey<String>).value];
          },
  );
}

// ---- content reuse ----

class _CrRow {
  _CrRow(this.id);
  final String id;
  int revision = 0;
}

class _CrCell extends StatelessWidget {
  const _CrCell(this.row, this.builds);
  final _CrRow row;
  final Map<String, int> builds;

  @override
  Widget build(BuildContext context) {
    builds.update(row.id, (count) => count + 1, ifAbsent: () => 1);
    return SizedBox(
      height: 40,
      child: Text(
        '${row.id} r${row.revision}',
        style: TextStyle(color: Theme.of(context).colorScheme.primary),
      ),
    );
  }
}

Widget _crHost(MzSliverChildDelegate data, {Color seed = Colors.blue}) =>
    testHost(
      [MzSliver(delegate: data)],
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: seed)),
      scaffold: true,
    );

// ---- row cost ----

// What a row of an MzSliver carries for the features its list uses,
// counted (not timed): a list pays per row only for the wrappers of the
// settings it is given (ticker modes, reuse, reorder). Its row builds the
// content and its one render object is the row's semantic index and
// repaint boundary, so a row costs fewer elements than a SliverList's. The
// reorder wrapper (a State per row) is there only with reorder, as
// SliverReorderableList alone wraps its items; turning a configuration's
// `enabled` on or off keeps each row's subtree.

const double _rcRow = 40;

class _RcCell extends StatelessWidget {
  const _RcCell(this.index);
  final int index;
  @override
  Widget build(BuildContext context) => const SizedBox(height: _rcRow);
}

Widget _cell(BuildContext context, int index) => _RcCell(index);

Widget _rcPlaceholder(BuildContext context, int index) =>
    const SizedBox(height: _rcRow);

const MzSliverChildDelegate _rcData = MzSliverChildBuilderDelegate(
  childCount: 1000,
  itemExtent: _rcRow,
  builder: _cell,
);

Widget _rcHost(Widget sliver, {ScrollController? controller}) => Localizations(
  locale: const Locale('en'),
  delegates: const [DefaultWidgetsLocalizations.delegate],
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(400, 400)),
      child: ScrollConfiguration(
        behavior: const ScrollBehavior().copyWith(
          overscroll: false,
          scrollbars: false,
        ),
        child: CustomScrollView(controller: controller, slivers: [sliver]),
      ),
    ),
  ),
);

/// The widget types between the sliver and the first row's content.
List<String> _rowChain(WidgetTester tester) {
  final cell = tester.element(find.byType(_RcCell).first);
  final chain = <String>[];
  cell.visitAncestorElements((ancestor) {
    if (ancestor is RenderObjectElement &&
        ancestor.renderObject is RenderSliver) {
      return false;
    }
    final name = ancestor.widget.runtimeType.toString();
    final lt = name.indexOf('<');
    chain.add(lt < 0 ? name : name.substring(0, lt));
    return true;
  });
  return chain.reversed.toList();
}

/// The States between the sliver and the first row's content.
int _rowStates(WidgetTester tester) {
  final cell = tester.element(find.byType(_RcCell).first);
  var states = 0;
  cell.visitAncestorElements((ancestor) {
    if (ancestor is RenderObjectElement &&
        ancestor.renderObject is RenderSliver) {
      return false;
    }
    if (ancestor is StatefulElement) states++;
    return true;
  });
  return states;
}

/// Change notifiers (value notifiers, focus nodes, ...) created while
/// [body] runs.
Future<int> _notifiersCreated(Future<void> Function() body) async {
  var created = 0;
  void listener(ObjectEvent event) {
    if (event is ObjectCreated && event.className == 'ChangeNotifier') {
      created++;
    }
  }

  FlutterMemoryAllocations.instance.addListener(listener);
  try {
    await body();
  } finally {
    FlutterMemoryAllocations.instance.removeListener(listener);
  }
  return created;
}

// ---- ticker mode ----

class _Probe extends StatefulWidget {
  const _Probe(this.row, this.number);
  final String row;
  final int number;
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> with SingleTickerProviderStateMixin {
  late final AnimationController animation;
  @override
  void initState() {
    super.initState();
    animation = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..addListener(() => ticks++);
  }

  int ticks = 0;
  ValueListenable<TickerModeData> get mode =>
      TickerMode.getValuesNotifier(context);
  @override
  void dispose() {
    animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _TkRow extends StatefulWidget {
  const _TkRow(this.id, this.retired);
  final String id;
  final List<String> retired;
  @override
  State<_TkRow> createState() => _TkRowState();
}

class _TkRowState extends State<_TkRow> with AutomaticKeepAliveClientMixin {
  late final editors = List.generate(3, (_) => TextEditingController());
  final focus = FocusNode();
  @override
  bool get wantKeepAlive => widget.id == 'id0';
  @override
  void dispose() {
    widget.retired.add(widget.id);
    for (final editor in editors) {
      editor.dispose();
    }
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return SizedBox(
      height: 160,
      child: Column(
        children: [
          for (var i = 0; i < 3; i++)
            SizedBox(
              height: 36,
              child: TextField(
                key: ValueKey('edit-${widget.id}-$i'),
                controller: editors[i],
                focusNode: i == 0 ? focus : null,
                decoration: const InputDecoration(isDense: true),
              ),
            ),
          Row(
            children: [
              Checkbox(value: false, onChanged: (_) {}),
              IconButton(onPressed: () {}, icon: const Icon(Icons.edit)),
            ],
          ),
          for (var i = 0; i < 4; i++) _Probe(widget.id, i),
        ],
      ),
    );
  }
}

MzSliverChildDelegate _tkData(
  List<String> retired, {
  bool shifted = false,
  bool removeFirst = false,
}) {
  String id(int i) =>
      removeFirst ? 'id${i + 1}' : 'id${shifted && i < 3 ? (i + 2) % 3 : i}';
  return testIndexed(
    itemCount: removeFirst ? 99999 : 100000,
    dataVersion: (shifted, removeFirst),
    idAt: id,
    extentAt: (_) => 160,
    itemBuilder: (_, i) => _TkRow(id(i), retired),
  );
}

Widget _tkHost(
  MzSliverChildDelegate data, {
  bool enabled = true,
  bool forceFrames = false,
  bool grid = false,
  ScrollController? scroll,
}) => MaterialApp(
  home: AutofillGroup(
    onDisposeAction: AutofillContextAction.cancel,
    child: TickerMode(
      enabled: enabled,
      forceFrames: forceFrames,
      child: Scaffold(
        body: CustomScrollView(
          controller: scroll,
          slivers: [
            MzSliver(
              delegate: data,
              addTickerModes: true,
              layout: grid
                  ? const MzGridLayout(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisExtent: 160,
                      ),
                    )
                  : const MzListLayout(),
            ),
          ],
        ),
      ),
    ),
  ),
);

Iterable<_ProbeState> _probes(WidgetTester tester) =>
    tester.stateList<_ProbeState>(find.byType(_Probe, skipOffstage: false));

// ---- parked tickers ----

// A parked row (one a data update or a jump dropped, waiting to unmount
// over the next frames, or a row pooled for reuse) is offstage: its
// animations stop, as under an `Offstage` or a `Visibility` that keeps
// state, and run again when the row comes back.

class _Spinner extends StatefulWidget {
  const _Spinner(this.id, this.ticks);
  final String id;
  final Map<String, int> ticks;
  @override
  State<_Spinner> createState() => _SpinnerState();
}

class _SpinnerState extends State<_Spinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController animation;

  @override
  void initState() {
    super.initState();
    animation =
        AnimationController(vsync: this, duration: const Duration(seconds: 1))
          ..addListener(
            () =>
                widget.ticks.update(widget.id, (n) => n + 1, ifAbsent: () => 1),
          )
          ..repeat();
  }

  @override
  void dispose() {
    animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: 40, child: Text(widget.id));
}

MzSliverChildDelegate _ptData(List<String> ids, Map<String, int> ticks) =>
    testIndexed(
      itemCount: ids.length,
      idAt: (i) => ids[i],
      extentAt: (_) => 40,
      itemBuilder: (_, i) => _Spinner(ids[i], ticks),
      dataVersion: Object(),
    );

Widget _ptHost(
  MzSliverChildDelegate data, {
  MzMountPacing? pacing,
  MzSliverItemReuse? itemReuse,
  ScrollController? scroll,
}) => MaterialApp(
  home: SizedBox(
    height: 400,
    child: CustomScrollView(
      controller: scroll,
      scrollCacheExtent: const ScrollCacheExtent.pixels(0),
      slivers: [
        MzSliver(
          delegate: data,
          pacing: pacedWith(pacing, (_, _) => const SizedBox(height: 40)),
          itemReuse: itemReuse,
        ),
      ],
    ),
  ),
);

// ---- wrapper settings ----

// MzSliverElement.update: a new wrapper setting reaches the mounted
// items when the list keeps its data instance, as
// SliverMultiBoxAdaptorElement.update rebuilds its children for a new
// delegate.

/// Row builds since the test started.
int _rowBuilds = 0;

Widget _wsRow(BuildContext context, int index) {
  _rowBuilds++;
  return _WsRow(label: 'row $index');
}

class _WsRow extends StatefulWidget {
  const _WsRow({required this.label});
  final String label;

  @override
  State<_WsRow> createState() => _WsRowState();
}

class _WsRowState extends State<_WsRow> {
  @override
  Widget build(BuildContext context) => Text(widget.label);
}

/// One instance for every pump, as the list's docs ask.
final MzSliverChildDelegate _wsData = testIndexed(
  itemCount: 5,
  idAt: (index) => 'r$index',
  extentAt: (_) => 40,
  itemBuilder: _wsRow,
  dataVersion: 1,
);

Widget _wsHost({
  bool itemFocusOrder = false,
  bool addSemanticIndexes = true,
  bool addRepaintBoundaries = true,
  bool addAutomaticKeepAlives = true,
  int semanticIndexOffset = 0,
  SemanticIndexCallback? semanticIndexCallback,
  bool mountBudgetIncludesLayout = false,
  int? chunkedMountBudget,
  Duration? mountTimeBudget,
}) => testHost([
  MzSliver(
    delegate: _wsData,
    focus: MzSliverFocus(addTraversalOrders: itemFocusOrder),
    addSemanticIndexes: addSemanticIndexes,
    addRepaintBoundaries: addRepaintBoundaries,
    addAutomaticKeepAlives: addAutomaticKeepAlives,
    semanticIndexOffset: semanticIndexOffset,
    semanticIndexCallback: semanticIndexCallback,
    pacing: MzMountPacing(
      mountBudgetIncludesLayout: mountBudgetIncludesLayout,
      chunkedMountBudget: chunkedMountBudget,
      mountTimeBudget: mountTimeBudget,
    ),
  ),
]);

Finder _above(String label, Type type) =>
    find.ancestor(of: find.text(label), matching: find.byType(type));

/// The semantic index of the row showing [label].
int? _semanticIndex(WidgetTester tester, String label) =>
    tester.getSemantics(find.text(label)).indexInParent;

int? _semanticIndexOf(Widget widget, int index) => index;

// ---- element regressions ----

class _Tint extends InheritedWidget {
  const _Tint({required this.value, required super.child});
  final String value;
  static String of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<_Tint>()!.value;
  @override
  bool updateShouldNotify(_Tint old) => old.value != value;
}

class _Disposing extends StatefulWidget {
  const _Disposing(this.id, this.disposed);
  final String id;
  final List<String> disposed;
  @override
  State<_Disposing> createState() => _DisposingState();
}

class _DisposingState extends State<_Disposing> {
  @override
  void dispose() {
    widget.disposed.add(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: 40, child: Text(widget.id));
}

Widget _erPlaceholder(BuildContext _, int _) => const SizedBox(height: 40);

Widget _erHost(
  MzSliverChildDelegate data, {
  int? budget,
  String tint = 'a',
  bool handsFocusOn = true,
  bool placeholders = false,
}) => MaterialApp(
  home: _Tint(
    value: tint,
    child: SizedBox(
      height: 400,
      child: CustomScrollView(
        scrollCacheExtent: const ScrollCacheExtent.pixels(0),
        slivers: [
          MzSliver(
            delegate: data,
            pacing: budget == null
                ? null
                : MzMountPacing(
                    chunkedMountBudget: budget,
                    placeholderBuilder: placeholders ? _erPlaceholder : null,
                  ),
            focus: MzSliverFocus(moveFocusOnRemove: handsFocusOn),
          ),
        ],
      ),
    ),
  ),
);

void main() {
  group('rebuild', () {
    for (final boundaries in [true, false]) {
      testWidgets(
        'cyclic identity remap keeps edited state boundaries=$boundaries',
        (tester) async {
          await tester.pumpWidget(
            host(rows(['a', 'b', 'c']), boundaries: boundaries),
          );
          final state = tester.state(editor('a'));
          await tester.enterText(
            find.byKey(const ValueKey('edit-a')),
            'caller edit',
          );
          await tester.pumpWidget(
            host(rows(['c', 'a', 'b']), boundaries: boundaries),
          );
          expect(tester.state(editor('a')), same(state));
          expect(
            tester
                .widget<TextField>(find.byKey(const ValueKey('edit-a')))
                .controller!
                .text,
            'caller edit',
          );
          expect(
            tester.getTopLeft(find.byKey(const ValueKey('edit-c'))).dy,
            lessThan(
              tester.getTopLeft(find.byKey(const ValueKey('edit-a'))).dy,
            ),
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
    testWidgets('insert removal and shrink retain surviving keyed children', (
      tester,
    ) async {
      await tester.pumpWidget(host(rows(['a', 'b', 'c'])));
      final state = tester.state(editor('c'));
      await tester.enterText(find.byKey(const ValueKey('edit-c')), 'kept');
      await tester.pumpWidget(host(rows(['new', 'c'])));
      expect(tester.state(editor('c')), same(state));
      expect(find.byKey(const ValueKey('edit-a')), findsNothing);
      expect(find.byKey(const ValueKey('edit-b')), findsNothing);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('edit-c')))
            .controller!
            .text,
        'kept',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
    testWidgets(
      'expansion remaps survivors beyond previous geometry capacity',
      (tester) async {
        await tester.pumpWidget(host(rows(['a', 'b', 'c'])));
        final state = tester.state(editor('c'));
        await tester.enterText(
          find.byKey(const ValueKey('edit-c')),
          'expanded',
        );
        await tester.pumpWidget(
          host(rows(['new1', 'new2', 'new3', 'a', 'b', 'c'])),
        );
        expect(tester.state(editor('c')), same(state));
        expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('edit-c')))
              .controller!
              .text,
          'expanded',
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
    testWidgets(
      'presentation updates preserve state without structural reindex',
      (tester) async {
        var metadataCalls = 0;
        MzSliverChildDelegate data(String suffix) => testIndexed(
          itemCount: 10000,
          idAt: (i) {
            metadataCalls++;
            return '$i';
          },
          extentAt: (_) => 48,
          dataVersion: 1,
          itemBuilder: (_, i) => _RbEditor(id: '$i', suffix: suffix),
        );
        await tester.pumpWidget(host(data('-before')));
        final state = tester.state(editor('0'));
        metadataCalls = 0;
        await tester.pumpWidget(host(data('-after')));
        expect(find.text('0-after'), findsOneWidget);
        expect(find.text('0-before'), findsNothing);
        expect(tester.state(editor('0')), same(state));
        expect(metadataCalls, lessThan(100));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  });

  group('parent rebuild', () {
    testWidgets('a setState above 100k rows touches only the rows on screen', (
      tester,
    ) async {
      final calls = _Calls();
      final ids = List.generate(100000, (i) => 'id$i');
      final key = GlobalKey<_PageState>();
      await tester.pumpWidget(
        _Page(key: key, ids: ids, calls: calls, dataVersion: ids),
      );
      expect(calls.kinds, greaterThanOrEqualTo(100000), reason: 'first index');
      final mounted = calls.builds;
      expect(find.text('id0 0'), findsOneWidget);

      for (var round = 1; round <= 3; round++) {
        calls.reset();
        key.currentState!.rebuild();
        await tester.pump();
        expect(find.text('id0 $round'), findsOneWidget);
        // No row is indexed again. Debug builds check the rows on screen
        // against the new delegate (a kind and an extent each, the extent
        // reading the kind), and no other row; release builds read none.
        expect(calls.kinds, kDebugMode ? lessThanOrEqualTo(2 * mounted) : 0);
        // The mounted rows rebuild, and each looks its key up once (as
        // SliverMultiBoxAdaptorElement does).
        expect(calls.builds, lessThanOrEqualTo(mounted));
        expect(calls.lookups, lessThanOrEqualTo(mounted));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('rows that move with the same count follow their keys', (
      tester,
    ) async {
      final calls = _Calls();
      var ids = List.generate(6000, (i) => 'id$i');
      await tester.pumpWidget(_Page(ids: ids, calls: calls, dataVersion: ids));
      final element = tester.element(find.byKey(const ValueKey('id3')));
      // A sort of the first rows: id3 goes to row 16.
      ids = [...ids.sublist(0, 20).reversed, ...ids.sublist(20)];
      calls.reset();
      // A sort is a new structure: the new list is its new version (none
      // would do as well), so the rows are read again once and the mounted
      // ones are looked up by key.
      await tester.pumpWidget(_Page(ids: ids, calls: calls, dataVersion: ids));
      expect(calls.kinds, greaterThanOrEqualTo(6000));
      expect(calls.lookups, greaterThan(0));
      expect(calls.lookups, lessThan(40));
      expect(tester.element(find.byKey(const ValueKey('id3'))), same(element));
      expect(tester.getTopLeft(find.byKey(const ValueKey('id3'))).dy, 16 * 40);
    });

    testWidgets('a new dataVersion announces new kinds with the same count', (
      tester,
    ) async {
      final calls = _Calls();
      final ids = List.generate(30, (i) => 'id$i');
      await tester.pumpWidget(
        _Page(
          ids: ids,
          calls: calls,
          headers: const {'id0', 'id10'},
          dataVersion: 0,
        ),
      );
      final list = tester.renderObject<RenderMzSliver>(
        find.byType(RawMzSliver),
      );
      expect(list.isPinnedItem(10), isTrue);
      // An item moves from the first group into the second: the header goes
      // from index 10 to index 9, and the count stays.
      calls.reset();
      await tester.pumpWidget(
        _Page(
          ids: ids,
          calls: calls,
          headers: const {'id0', 'id9'},
          dataVersion: 1,
        ),
      );
      expect(calls.kinds, greaterThanOrEqualTo(30));
      expect(list.isPinnedItem(9), isTrue);
      expect(list.isPinnedItem(10), isFalse);
    });

    testWidgets('a new itemExtent is a change of structure', (tester) async {
      final calls = _Calls();
      final ids = List.generate(30, (i) => 'id$i');
      await tester.pumpWidget(_Page(ids: ids, calls: calls));
      calls.reset();
      await tester.pumpWidget(_Page(ids: ids, calls: calls, itemExtent: 60));
      expect(calls.kinds, greaterThanOrEqualTo(30));
      expect(tester.getTopLeft(find.byKey(const ValueKey('id2'))).dy, 120);
    });

    testWidgets('new kinds of rows on screen show under a held version', (
      tester,
    ) async {
      final calls = _Calls();
      final ids = List.generate(30, (i) => 'id$i');
      // Measured rows: only the kinds change. (A row whose declared extent
      // changes with its kind is read again: see sliver_test.dart.)
      Widget page(Set<String> headers) => _Page(
        ids: ids,
        calls: calls,
        headers: headers,
        itemExtent: null,
        dataVersion: 0,
      );
      await tester.pumpWidget(page(const {'id0', 'id10'}));
      await tester.pumpWidget(page(const {'id0', 'id9'}));
      expect(tester.takeException(), isNull);
      final list = tester.renderObject<RenderMzSliver>(
        find.byType(RawMzSliver),
      );
      expect(list.isPinnedItem(9), isTrue);
      expect(list.isPinnedItem(10), isFalse);
    });

    testWidgets('new kinds off screen without a dataVersion show', (
      tester,
    ) async {
      final ids = List.generate(3000, (i) => 'id$i');
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Widget page(Set<String> headers) => MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            controller: controller,
            slivers: [
              MzSliver.builder(
                itemCount: ids.length,
                itemExtent: 40,
                itemKindBuilder: (i) => headers.contains(ids[i])
                    ? const MzSliverItemKind.header(level: 0)
                    : MzSliverItemKind.item,
                itemBuilder: (context, i) => SizedBox(
                  key: ValueKey(ids[i]),
                  height: 40,
                  child: Text(ids[i]),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(page(const {'id0', 'id2000'}));
      final list = tester.renderObject<RenderMzSliver>(
        find.byType(RawMzSliver),
      );
      expect(list.isPinnedItem(2000), isTrue);
      // The header far below the view moves up one row, the count stays, and
      // the app passes no version: the new delegate is read again.
      await tester.pumpWidget(page(const {'id0', 'id1999'}));
      expect(tester.takeException(), isNull);
      controller.jumpTo(2005 * 40.0);
      await tester.pump();
      expect(list.isPinnedItem(1999), isTrue);
      expect(list.isPinnedItem(2000), isFalse);
      expect(find.text('id1999'), findsOneWidget);
    });
  });

  group('key remap', () {
    for (final grid in [false, true]) {
      testWidgets('100k keyed remap keeps focus and edits, grid=$grid', (
        tester,
      ) async {
        const count = 100000;
        final disposed = <String>[];
        final lookups = [0];
        final layout = grid
            ? const MzGridLayout(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisExtent: 48,
                ),
              )
            : const MzListLayout();
        final ids = List.generate(count, (i) => 'id$i');
        await tester.pumpWidget(
          _krHost(
            _rows(ids, disposed: disposed, lookups: lookups),
            layout: layout,
          ),
        );
        final finder = find.byKey(const ValueKey('editor-id0'));
        final field = tester.widget<TextField>(finder);
        field.focusNode!.requestFocus();
        await tester.enterText(finder, 'retained edit');
        // The first three rows rotate: id0 goes to index 1.
        final shifted = [ids[2], ids[0], ids[1], ...ids.skip(3)];
        lookups[0] = 0;
        final counters = debugMzSliverCounters = MzSliverCounters();
        addTearDown(() => debugMzSliverCounters = null);
        await tester.pumpWidget(
          _krHost(
            _rows(shifted, disposed: disposed, lookups: lookups),
            layout: layout,
          ),
        );
        debugMzSliverCounters = null;
        // Only the mounted rows build again.
        expect(counters.rowsBuilt, lessThan(100));
        final current = tester.widget<TextField>(finder);
        expect(current.controller, same(field.controller));
        expect(current.focusNode!.hasFocus, isTrue);
        expect(current.controller!.text, 'retained edit');
        // One lookup per mounted row (element and its height), not per row.
        expect(lookups[0], lessThan(200));
        expect(disposed, isEmpty);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a row the data drops is disposed, the others keep state', (
      tester,
    ) async {
      final disposed = <String>[];
      final ids = List.generate(1000, (i) => 'id$i');
      await tester.pumpWidget(
        _krHost(_rows(ids, disposed: disposed, lookups: [0])),
      );
      final kept = find.byKey(const ValueKey('editor-id1'));
      final controller = tester.widget<TextField>(kept).controller;
      await tester.enterText(kept, 'kept edit');
      await tester.pumpWidget(
        _krHost(_rows(ids.sublist(1), disposed: disposed, lookups: [0])),
      );
      expect(disposed, ['id0']);
      expect(tester.widget<TextField>(kept).controller, same(controller));
      expect(controller!.text, 'kept edit');
    });

    // Rewritten in slivers wave 2a (row identity): the list keeps no key of
    // a row that is not mounted, so a new data version carries the measured
    // heights of the mounted rows only (as RenderSliverList keeps the sizes
    // of its children); it used to look up every measured row and carry all
    // of them.
    testWidgets('a keyed remap moves the measured heights of mounted rows '
        'with them, and estimates the others', (tester) async {
      const count = 2000;
      double heightOf(String id) => 20 + int.parse(id.substring(2)) % 5;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final lookups = [0];
      MzSliverChildBuilderDelegate rows(List<String> ids) {
        final positions = {for (var i = 0; i < ids.length; i++) ids[i]: i};
        return MzSliverChildBuilderDelegate(
          childCount: ids.length,
          // Announces the move: the mounted rows follow their keys.
          dataVersion: ids,
          builder: (_, i) => SizedBox(
            key: ValueKey<String>(ids[i]),
            height: heightOf(ids[i]),
            child: Text(ids[i]),
          ),
          findChildIndexCallback: (key) {
            lookups[0]++;
            return positions[(key as ValueKey<String>).value];
          },
        );
      }

      final ids = List.generate(count, (i) => 'id$i');
      await tester.pumpWidget(_krHost(rows(ids), controller: controller));
      // Measure every row.
      while (controller.offset < controller.position.maxScrollExtent) {
        controller.jumpTo(
          (controller.offset + 500).clamp(
            0,
            controller.position.maxScrollExtent,
          ),
        );
        await tester.pump();
      }
      final total = ids.fold<double>(0, (sum, id) => sum + heightOf(id));
      expect(controller.position.maxScrollExtent + 600, closeTo(total, 1e-6));
      controller.jumpTo(0);
      await tester.pump();
      lookups[0] = 0;
      final reversed = ids.reversed.toList();
      await tester.pumpWidget(_krHost(rows(reversed), controller: controller));
      // About two lookups per mounted row (its element and its height), not
      // one per measured row.
      expect(lookups[0], lessThan(200));
      // The rows on screen show their own heights, at their new places.
      var shownTop = 0.0;
      for (var i = 0; i < 10; i++) {
        expect(
          tester.getTopLeft(find.text(reversed[i])).dy,
          closeTo(shownTop, 1e-6),
          reason: reversed[i],
        );
        shownTop += heightOf(reversed[i]);
      }
      // The rows scrolled away take estimates until they lay out again;
      // measuring them again makes the extent exact.
      while (controller.offset < controller.position.maxScrollExtent) {
        controller.jumpTo(
          (controller.offset + 500).clamp(
            0,
            controller.position.maxScrollExtent,
          ),
        );
        await tester.pump();
      }
      expect(controller.position.maxScrollExtent + 600, closeTo(total, 1e-6));
      // A far row sits where the reversed heights put it.
      var top = 0.0;
      for (var i = 0; i < 1500; i++) {
        top += heightOf(reversed[i]);
      }
      controller.jumpTo(top);
      await tester.pump();
      expect(tester.getTopLeft(find.text(reversed[1500])).dy, closeTo(0, 1e-6));
    });

    testWidgets('a keyed remap looks up no row of declared extent that is '
        'scrolled away', (tester) async {
      // Rows of declared extent carry no measured height: a change looks up
      // the mounted ones only, however many rows built before.
      const count = 3000;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final disposed = <String>[];
      final lookups = [0];
      final ids = List.generate(count, (i) => 'id$i');
      await tester.pumpWidget(
        _krHost(
          _rows(ids, disposed: disposed, lookups: lookups),
          controller: controller,
        ),
      );
      // Build every row once.
      while (controller.offset < controller.position.maxScrollExtent) {
        controller.jumpTo(
          (controller.offset + 500).clamp(
            0,
            controller.position.maxScrollExtent,
          ),
        );
        await tester.pump();
      }
      controller.jumpTo(0);
      await tester.pump();
      lookups[0] = 0;
      final reversed = ids.reversed.toList();
      await tester.pumpWidget(
        _krHost(
          _rows(reversed, disposed: disposed, lookups: lookups),
          controller: controller,
        ),
      );
      // About two per mounted row (its element and its key), not one per
      // row built before.
      expect(lookups[0], lessThan(200));
      expect(find.text('id${count - 1}'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a moved row keeps its state and focus', (tester) async {
      final disposed = <String>[];
      var ids = List.generate(100, (i) => 'id$i');
      await tester.pumpWidget(
        _krHost(_rows(ids, disposed: disposed, lookups: [0], dataVersion: ids)),
      );
      final finder = find.byKey(const ValueKey('editor-id1'));
      final field = tester.widget<TextField>(finder);
      field.focusNode!.requestFocus();
      await tester.pump();
      ids = [...ids]
        ..removeAt(1)
        ..insert(4, 'id1');
      await tester.pumpWidget(
        _krHost(_rows(ids, disposed: disposed, lookups: [0], dataVersion: ids)),
      );
      final current = tester.widget<TextField>(finder);
      expect(current.controller, same(field.controller));
      expect(current.focusNode!.hasFocus, isTrue);
      expect(disposed, isEmpty);
    });

    testWidgets('rows without keys stay at their index', (tester) async {
      final disposed = <String>[];
      MzSliverChildBuilderDelegate rows(List<String> ids) =>
          MzSliverChildBuilderDelegate(
            childCount: ids.length,
            itemExtent: 48,
            dataVersion: ids,
            builder: (_, i) => _KrEditor(ids[i], disposed),
          );
      await tester.pumpWidget(_krHost(rows(['a', 'b', 'c'])));
      final first = tester.state<_KrEditorState>(find.byType(_KrEditor).first);
      await tester.pumpWidget(_krHost(rows(['x', 'a', 'b', 'c'])));
      // The element at index 0 is kept and shows the new row 'x'.
      expect(
        tester.state<_KrEditorState>(find.byType(_KrEditor).first),
        same(first),
      );
      expect(disposed, isEmpty);
    });

    testWidgets('keyed rows without a callback rebuild a changed key', (
      tester,
    ) async {
      final disposed = <String>[];
      MzSliverChildBuilderDelegate rows(List<String> ids) =>
          MzSliverChildBuilderDelegate(
            childCount: ids.length,
            itemExtent: 48,
            dataVersion: ids,
            builder: (_, i) =>
                _KrEditor(ids[i], disposed, key: ValueKey<String>(ids[i])),
          );
      await tester.pumpWidget(_krHost(rows(['a', 'b', 'c'])));
      await tester.pumpWidget(_krHost(rows(['x', 'a', 'b', 'c'])));
      // Flutter's rule: each index keeps its element; its content's key
      // changed, so the content mounts again (state not carried).
      expect(disposed, unorderedEquals(['a', 'b', 'c']));
      expect(find.byType(_KrEditor), findsNWidgets(4));
    });
  });

  group('content reuse', () {
    late List<_CrRow> rows;
    late Map<String, int> builds;
    var version = 0;

    MzSliverChildDelegate source({bool reuse = true}) {
      final current = [...rows];
      return testIndexed(
        itemCount: current.length,
        idAt: (i) => current[i].id,
        extentAt: (_) => 40,
        itemBuilder: (_, i) => _CrCell(current[i], builds),
        revisionAt: reuse ? (i) => current[i].revision : null,
        dataVersion: version++,
      );
    }

    setUp(() {
      rows = [for (var i = 0; i < 1000; i++) _CrRow('row$i')];
      builds = {};
    });

    testWidgets('unchanged revisions keep built rows across new data', (
      tester,
    ) async {
      await tester.pumpWidget(_crHost(source()));
      // Off-screen rows may finish mounting over the next frames.
      await tester.pumpAndSettle();
      final mounted = builds.length;
      expect(mounted, greaterThan(5));
      builds.clear();

      rows[2].revision++;
      await tester.pumpWidget(_crHost(source()));
      expect(builds, {'row2': 1});
      expect(find.text('row2 r1'), findsOneWidget);
    });

    testWidgets('unchanged items keep their elements across new data', (
      tester,
    ) async {
      await tester.pumpWidget(_crHost(source()));
      await tester.pumpAndSettle();

      // Only the changed item's wrappers rebuild, not every mounted item's.
      // Each row's content is built by its row widget (an MzItemRow in a
      // list that does not reorder): the row text of each such row that
      // rebuilt.
      final rebuilt = <String>[];
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget is! MzItemRow) return;
        final texts = <String>[];
        void visit(Element e) {
          if (e.widget case Text(:final data?) when data.startsWith('row')) {
            texts.add(data);
          }
          e.visitChildren(visit);
        }

        element.visitChildren(visit);
        if (texts.length == 1) rebuilt.add(texts.single);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      rows[2].revision++;
      await tester.pumpWidget(_crHost(source()));
      debugOnRebuildDirtyWidget = null;

      expect(rebuilt, ['row2 r0']);
      expect(find.text('row2 r1'), findsOneWidget);
      expect(find.text('row3 r0'), findsOneWidget);
    });

    testWidgets('structural edits move rows without rebuilding them', (
      tester,
    ) async {
      await tester.pumpWidget(_crHost(source()));
      await tester.pumpAndSettle();
      builds.clear();

      rows.insertAll(0, [_CrRow('new0'), _CrRow('new1')]);
      await tester.pumpWidget(_crHost(source()));
      expect(builds.keys, containsAll(['new0', 'new1']));
      expect(builds.keys.where((id) => id.startsWith('row')), isEmpty);
      expect(tester.getTopLeft(find.text('row0 r0')).dy, 80);
    });

    testWidgets('rows a structural edit moves out of view are not rebuilt', (
      tester,
    ) async {
      await tester.pumpWidget(_crHost(source(reuse: false)));
      await tester.pumpAndSettle();
      builds.clear();

      // Without revisions every moved row is stale; only the rows still in
      // view (or the cache area) rebuild, not the ones pushed out of it.
      rows.insertAll(0, [for (var i = 0; i < 40; i++) _CrRow('new$i')]);
      await tester.pumpWidget(_crHost(source(reuse: false)));
      await tester.pumpAndSettle();
      expect(builds.keys.where((id) => id.startsWith('row')), isEmpty);
      expect(find.text('new0 r0'), findsOneWidget);

      // A stale row that scrolls back into view rebuilds with new content.
      rows.removeRange(0, 40);
      rows[0].revision++;
      await tester.pumpWidget(_crHost(source(reuse: false)));
      await tester.pumpAndSettle();
      expect(find.text('row0 r1'), findsOneWidget);
    });

    testWidgets('headers a structural edit moves out of view are not rebuilt', (
      tester,
    ) async {
      MzSliverChildDelegate grouped() {
        final current = [...rows];
        return testIndexed(
          itemCount: current.length,
          idAt: (i) => current[i].id,
          kindAt: (i) => current[i].id.endsWith('0')
              ? TestRowKind.header
              : TestRowKind.item,
          extentAt: (_) => 40,
          itemBuilder: (_, i) => _CrCell(current[i], builds),
          dataVersion: version++,
        );
      }

      await tester.pumpWidget(_crHost(grouped()));
      await tester.pumpAndSettle();
      expect(builds.keys, contains('row10'));
      builds.clear();

      // Moved headers are stale like moved items: the layout rebuilds the
      // ones it keeps and drops the others unbuilt.
      rows.insertAll(0, [for (var i = 1; i < 40; i++) _CrRow('new$i')]);
      await tester.pumpWidget(_crHost(grouped()));
      await tester.pumpAndSettle();
      expect(builds.keys.where((id) => id.startsWith('row')), isEmpty);
      expect(find.text('new1 r0'), findsOneWidget);

      // A stale header that comes back into view and pins shows new content.
      rows.removeRange(0, 39);
      rows[0].revision++;
      await tester.pumpWidget(_crHost(grouped()));
      await tester.pumpAndSettle();
      expect(find.text('row0 r1'), findsOneWidget);
      expect(tester.getTopLeft(find.text('row0 r1')).dy, 0);
    });

    testWidgets('inherited dependency changes still rebuild reused rows', (
      tester,
    ) async {
      await tester.pumpWidget(_crHost(source()));
      builds.clear();

      await tester.pumpWidget(_crHost(source(), seed: Colors.red));
      await tester.pumpAndSettle();
      expect(builds['row0'], greaterThanOrEqualTo(1));
      final text = tester.widget<Text>(find.text('row0 r0'));
      expect(
        text.style!.color,
        ColorScheme.fromSeed(seedColor: Colors.red).primary,
      );
    });

    testWidgets('without revisions every mounted row rebuilds', (tester) async {
      await tester.pumpWidget(_crHost(source(reuse: false)));
      // Off-screen rows mount in time-paced frames: let them all land first.
      await tester.pumpAndSettle();
      final mounted = builds.length;
      builds.clear();

      await tester.pumpWidget(_crHost(source(reuse: false)));
      await tester.pumpAndSettle();
      expect(builds.length, mounted);
    });

    testWidgets('dropped rows release their retained widgets', (tester) async {
      await tester.pumpWidget(_crHost(source()));
      builds.clear();

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 2000));
      await tester.pumpAndSettle();
      // Scrolled-away rows were dropped, so returning builds them again.
      expect(builds['row0'], 1);
    });

    testWidgets('a data update reads each mounted row revision once', (
      tester,
    ) async {
      var reads = 0;
      MzSliverChildDelegate counted() {
        final current = [...rows];
        return testIndexed(
          itemCount: current.length,
          idAt: (i) => current[i].id,
          extentAt: (_) => 40,
          itemBuilder: (_, i) => _CrCell(current[i], builds),
          revisionAt: (i) {
            reads++;
            return current[i].revision;
          },
          dataVersion: version++,
        );
      }

      await tester.pumpWidget(_crHost(counted()));
      final mounted = builds.length;
      // Every mounted row shows something new (a select all).
      for (final row in rows) {
        row.revision++;
      }
      reads = 0;
      builds.clear();
      await tester.pumpWidget(_crHost(counted()));
      expect(builds.length, mounted);
      expect(reads, mounted, reason: 'one revisionOf per row and update');
    });
  });

  group('row cost', () {
    testWidgets('a bare list wraps its rows like a SliverList', (tester) async {
      late int notifiers;
      notifiers = await _notifiersCreated(
        () => tester.pumpWidget(_rcHost(const MzSliver(delegate: _rcData))),
      );
      final rows = find.byType(_RcCell, skipOffstage: false).evaluate().length;
      expect(rows, greaterThan(10));
      expect(_rowChain(tester), [
        'AutomaticKeepAlive',
        'KeepAlive',
        'NotificationListener',
        // The row, which builds the content and then its one render object,
        // the row's semantic index and repaint boundary too. A stateless
        // widget: no reorder wrapper in a list that does not reorder.
        'MzItemRow',
        '_MzBoundaryItemBox',
      ]);
      // Nothing per row: no reorder wrapper listening to the list, no ticker
      // mode of its own.
      expect(notifiers, lessThan(rows));
      // One State per row, the keep-alive's, as in a SliverList.
      expect(_rowStates(tester), 1);
    });

    testWidgets('a list that reorders wraps its rows for the drag', (
      tester,
    ) async {
      await tester.pumpWidget(
        _rcHost(
          MzSliver(
            delegate: _rcData,
            reorder: MzReorderConfig(onReorder: (_) {}),
          ),
        ),
      );
      expect(_rowChain(tester), [
        'AutomaticKeepAlive',
        'KeepAlive',
        'NotificationListener',
        // The reorder wrapper (with reorder only, as SliverReorderableList
        // alone wraps its items), which builds the row: one render object,
        // the row's semantic index and repaint boundary too.
        'MzReorderableItem',
        '_MzBoundaryItemBox',
      ]);
      // The reorder wrapper's State besides the keep-alive's.
      expect(_rowStates(tester), 2);
    });

    testWidgets('addTickerModes gives each row a ticker mode of its own', (
      tester,
    ) async {
      await tester.pumpWidget(
        _rcHost(const MzSliver(delegate: _rcData, addTickerModes: true)),
      );
      expect(_rowChain(tester), [
        // Outermost: a parked row updates only the wrappers that follow it.
        'TickerMode',
        '_EffectiveTickerMode',
        'AutomaticKeepAlive',
        'KeepAlive',
        'NotificationListener',
        // The row, which builds the content and then its one render object,
        // the row's semantic index and repaint boundary too. A stateless
        // widget: no reorder wrapper in a list that does not reorder.
        'MzItemRow',
        '_MzBoundaryItemBox',
      ]);
    });

    testWidgets('row reuse gives each row a ticker mode that mutes it, and '
        'no focus node of its own', (tester) async {
      await tester.pumpWidget(
        _rcHost(
          const MzSliver(delegate: _rcData, itemReuse: MzSliverItemReuse()),
        ),
      );
      expect(_rowChain(tester), [
        // Mutes the row while it is pooled (parked). Outermost: a row that
        // parks updates only it. The list's traversal policy passes over a
        // pooled row: no focus wrapper per row.
        'TickerMode',
        '_EffectiveTickerMode',
        'AutomaticKeepAlive',
        'KeepAlive',
        'NotificationListener',
        // The row, which builds the content and then its one render object,
        // the row's semantic index and repaint boundary too. A stateless
        // widget: no reorder wrapper in a list that does not reorder.
        'MzItemRow',
        '_MzBoundaryItemBox',
      ]);
    });

    testWidgets('mount pacing times its rows with no wrapper of its own', (
      tester,
    ) async {
      await tester.pumpWidget(
        _rcHost(
          const MzSliver(
            delegate: _rcData,
            pacing: MzMountPacing(mountBudgetIncludesLayout: true),
          ),
        ),
      );
      expect(_rowChain(tester), [
        // Mutes the row while it is parked; outermost, so a row that parks
        // updates only it. The list times the row's mount; the row's box
        // times its first layout and first paint.
        'TickerMode',
        '_EffectiveTickerMode',
        'AutomaticKeepAlive',
        'KeepAlive',
        'NotificationListener',
        // The row, which builds the content and then its one render object,
        // the row's semantic index and repaint boundary too. A stateless
        // widget: no reorder wrapper in a list that does not reorder.
        'MzItemRow',
        '_MzBoundaryItemBox',
      ]);
    });

    testWidgets('a placeholder that fills in is timed with no wrapper of '
        'its own', (tester) async {
      // Pacing that counts layout and paint, with placeholders: the rows
      // past the first frame's budget wait as placeholders and fill in.
      await tester.pumpWidget(
        _rcHost(
          const MzSliver(
            delegate: MzSliverChildBuilderDelegate(
              childCount: 1000,
              itemExtent: _rcRow,
              builder: _cell,
            ),
            pacing: MzMountPacing(
              progressiveMounting: true,
              chunkedMountBudget: 1,
              mountBudgetIncludesLayout: true,
              placeholderBuilder: _rcPlaceholder,
            ),
          ),
        ),
      );
      expect(find.byType(_RcCell), findsOneWidget);
      await tester.pumpAndSettle();
      final cells = find.byType(_RcCell).evaluate().toList();
      expect(cells.length, greaterThan(1));
      final filledIn = cells.last;
      final chain = <String>[];
      filledIn.visitAncestorElements((ancestor) {
        if (ancestor is RenderObjectElement &&
            ancestor.renderObject is RenderSliver) {
          return false;
        }
        final name = ancestor.widget.runtimeType.toString();
        final lt = name.indexOf('<');
        chain.add(lt < 0 ? name : name.substring(0, lt));
        return true;
      });
      expect(chain.reversed, [
        'TickerMode',
        '_EffectiveTickerMode',
        'AutomaticKeepAlive',
        'KeepAlive',
        'NotificationListener',
        // The placeholder's row, which builds the content once it is ready.
        'MzFillIn',
        'MzItemRow',
        '_MzBoundaryItemBox',
      ]);
    });

    testWidgets('a bare list schedules no frame callback while it mounts', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _rcHost(const MzSliver(delegate: _rcData), controller: controller),
      );
      // A scroll that mounts new rows schedules nothing either: no budget to
      // reset, nothing to promote or release.
      controller.jumpTo(200);
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
      // The scroll's end asks for one more frame, as with a SliverList; the
      // list asks for none after it.
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('progressive mounting parks no row a normal scroll drops', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _rcHost(
          const MzSliver(
            delegate: _rcData,
            pacing: MzMountPacing(progressiveMounting: true),
          ),
          controller: controller,
        ),
      );
      await tester.pumpAndSettle();
      var parked = 0;
      for (var i = 0; i < 10; i++) {
        controller.jumpTo(controller.offset + 24);
        await tester.pump(const Duration(milliseconds: 16));
        // Parked rows are offstage children of the list.
        parked +=
            find.byType(_RcCell, skipOffstage: false).evaluate().length -
            find.byType(_RcCell).evaluate().length;
      }
      // The rows that scrolled out are gone at once, as without progressive
      // mounting: none waits offstage for a later frame to unmount it.
      expect(parked, 0);
    });

    testWidgets('progressive mounting still paces rows a data change drops', (
      tester,
    ) async {
      MzSliverChildDelegate data(int count) => testIndexed(
        itemCount: count,
        idAt: (i) => '$i',
        extentAt: (_) => _rcRow,
        itemBuilder: _cell,
      );
      Widget list(int count) => _rcHost(
        MzSliver(
          delegate: data(count),
          pacing: const MzMountPacing(progressiveMounting: true),
        ),
      );
      await tester.pumpWidget(list(1000));
      await tester.pumpAndSettle();
      // Rows that leave at once (a filter) unmount over the next frames.
      await tester.pumpWidget(list(0));
      expect(find.byType(_RcCell, skipOffstage: false), findsWidgets);
      expect(find.byType(_RcCell), findsNothing);
      await tester.pumpAndSettle();
      expect(find.byType(_RcCell, skipOffstage: false), findsNothing);
    });
  });

  group('ticker mode', () {
    testWidgets('ticker ownership scales with mounted rows, not the dataset', (
      tester,
    ) async {
      final retired = <String>[];
      await tester.pumpWidget(_tkHost(_tkData(retired)));
      final probes = _probes(tester).toList();
      final byRow = <String, ValueListenable<TickerModeData>>{};
      final clients = <ValueListenable<TickerModeData>, int>{};
      for (final probe in probes) {
        final mode = probe.mode;
        final prior = byRow[probe.widget.row];
        if (prior != null) expect(mode, same(prior));
        byRow[probe.widget.row] = mode;
        clients[mode] = (clients[mode] ?? 0) + 1;
      }
      expect(byRow.length, greaterThan(1));
      expect(byRow.length, lessThan(30));
      expect(clients.length, byRow.length);
      expect(clients.values, everyElement(4));
      await tester.pumpWidget(const SizedBox());
      expect(retired.toSet().length, retired.length);
      expect(retired.length, byRow.length);
      expect(tester.takeException(), isNull);
    });

    testWidgets('inherited muting and elapsed animation resume remain intact', (
      tester,
    ) async {
      final data = _tkData([]);
      await tester.pumpWidget(_tkHost(data, forceFrames: true));
      final probes = _probes(tester).toList();
      for (final probe in probes) {
        expect(probe.mode.value.forceFrames, isTrue);
        unawaited(probe.animation.forward());
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(_tkHost(data, enabled: false, forceFrames: true));
      final ticks = probes.map((p) => p.ticks).toList();
      await tester.pump(const Duration(milliseconds: 500));
      for (var i = 0; i < probes.length; i++) {
        expect(probes[i].mode.value.enabled, isFalse);
        expect(probes[i].ticks, ticks[i]);
        expect(probes[i].animation.value, closeTo(0.1, 0.001));
      }
      await tester.pumpWidget(_tkHost(data, forceFrames: true));
      await tester.pump(const Duration(milliseconds: 10));
      for (final probe in probes) {
        expect(probe.mode.value.enabled, isTrue);
        expect(probe.animation.value, greaterThan(0.5));
      }
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'local notifier and edited state survive grid and keyed reorder',
      (tester) async {
        final retired = <String>[];
        final data = _tkData(retired);
        await tester.pumpWidget(_tkHost(data));
        final editor = find.byKey(const ValueKey('edit-id0-0'));
        final original = tester.widget<TextField>(editor);
        original.focusNode!.requestFocus();
        await tester.enterText(editor, 'retained edit');
        final before = _probes(tester).firstWhere((p) => p.widget.row == 'id0');
        final mode = before.mode;
        await tester.pumpWidget(_tkHost(data, grid: true));
        await tester.pumpWidget(
          _tkHost(_tkData(retired, shifted: true), grid: true),
        );
        final after = _probes(tester).firstWhere((p) => p.widget.row == 'id0');
        expect(after, same(before));
        expect(after.mode, same(mode));
        final current = tester.widget<TextField>(editor);
        expect(current.controller, same(original.controller));
        expect(current.focusNode, same(original.focusNode));
        expect(current.controller!.text, 'retained edit');
        expect(current.focusNode!.hasFocus, isTrue);
        await tester.pumpWidget(const SizedBox());
        expect(retired.toSet().length, retired.length);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'kept-alive row retains its owned notifier until real unmount',
      (tester) async {
        final retired = <String>[];
        final scroll = ScrollController();
        await tester.pumpWidget(_tkHost(_tkData(retired), scroll: scroll));
        final first = _probes(tester).firstWhere((p) => p.widget.row == 'id0');
        final mode = first.mode;
        scroll.jumpTo(4000);
        await tester.pump();
        final kept = _probes(tester).firstWhere((p) => p.widget.row == 'id0');
        expect(kept, same(first));
        expect(kept.mode, same(mode));
        expect(retired, isNot(contains('id0')));
        await tester.pumpWidget(
          _tkHost(_tkData(retired, removeFirst: true), scroll: scroll),
        );
        expect(retired.where((id) => id == 'id0'), hasLength(1));
        // The route and other rows remain alive; this row's owner must retire.
        expect(() => mode.addListener(() {}), throwsFlutterError);
        expect(_probes(tester), isNotEmpty);
        await tester.pumpWidget(const SizedBox());
        scroll.dispose();
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('parked tickers', () {
    final all = [for (var i = 0; i < 100; i++) 'r$i'];

    testWidgets('rows parked by a data update stop ticking until released', (
      tester,
    ) async {
      final ticks = <String, int>{};
      const pacing = MzMountPacing(chunkedMountBudget: 1);
      await tester.pumpWidget(_ptHost(_ptData(all, ticks), pacing: pacing));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      // The first ten rows leave the data: they park, one released a frame.
      await tester.pumpWidget(
        _ptHost(_ptData(all.sublist(10), ticks), pacing: pacing),
      );
      final parked = find.byType(_Spinner, skipOffstage: false);
      final r9 = tester
          .widgetList<_Spinner>(parked)
          .any((spinner) => spinner.id == 'r9');
      expect(r9, isTrue, reason: 'r9 is parked, not unmounted yet');
      final before = ticks['r9'];
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        tester
            .widgetList<_Spinner>(parked)
            .any((spinner) => spinner.id == 'r9'),
        isTrue,
      );
      expect(ticks['r9'], before, reason: 'a parked row does not animate');
      // A row that stays keeps ticking.
      final r10 = ticks['r10']!;
      await tester.pump(const Duration(milliseconds: 16));
      expect(ticks['r10'], greaterThan(r10));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a row that parks updates only the wrappers that follow it', (
      tester,
    ) async {
      final ticks = <String, int>{};
      const pacing = MzMountPacing(chunkedMountBudget: 1);
      await tester.pumpWidget(_ptHost(_ptData(all, ticks), pacing: pacing));
      // One row fills in a frame.
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      // The row's content: the widget under its wrappers.
      Widget contentOf(String id) => tester
          .element(
            find.ancestor(
              of: find.text(id, skipOffstage: false),
              matching: find.byType(_Spinner, skipOffstage: false),
            ),
          )
          .widget;
      final before = contentOf('r9');
      // The first ten rows leave the data: they park.
      await tester.pumpWidget(
        _ptHost(_ptData(all.sublist(10), ticks), pacing: pacing),
      );
      expect(
        TickerMode.valuesOf(
          tester.element(find.text('r9', skipOffstage: false)),
        ).enabled,
        isFalse,
      );
      // The row's content is the same widget: only the wrappers that follow
      // parking updated (its ticker mode, its inert reorder wrapper), not
      // the row.
      expect(contentOf('r9'), same(before));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('rows pooled for reuse stop ticking and tick again in use', (
      tester,
    ) async {
      final ticks = <String, int>{};
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _ptHost(
          _ptData(all, ticks),
          itemReuse: const MzSliverItemReuse(),
          scroll: scroll,
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      final states = tester
          .stateList<_SpinnerState>(find.byType(_Spinner, skipOffstage: false))
          .toList();
      // Shrink the list: the rows past its end go to the pool.
      await tester.pumpWidget(
        _ptHost(
          _ptData(all.sublist(0, 3), ticks),
          itemReuse: const MzSliverItemReuse(),
          scroll: scroll,
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      final pooled = states.where(
        (state) => state.mounted && !TickerMode.valuesOf(state.context).enabled,
      );
      expect(pooled, isNotEmpty, reason: 'pooled rows are muted');
      final shown = states.where(
        (state) => state.mounted && TickerMode.valuesOf(state.context).enabled,
      );
      expect(shown, hasLength(3));
      final pooledTicks = {for (final s in pooled) s: s.animation.value};
      await tester.pump(const Duration(milliseconds: 100));
      for (final MapEntry(key: state, value: value) in pooledTicks.entries) {
        expect(state.animation.value, value);
      }
      // Back in use, a pooled row animates again.
      await tester.pumpWidget(
        _ptHost(
          _ptData(all, ticks),
          itemReuse: const MzSliverItemReuse(),
          scroll: scroll,
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        states.where(
          (state) =>
              state.mounted && TickerMode.valuesOf(state.context).enabled,
        ),
        hasLength(states.where((state) => state.mounted).length),
      );
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('wrapper settings', () {
    testWidgets('itemFocusOrder reaches the mounted items', (tester) async {
      await tester.pumpWidget(_wsHost());
      expect(_above('row 2', FocusTraversalOrder), findsNothing);
      await tester.pumpWidget(_wsHost(itemFocusOrder: true));
      expect(_above('row 2', FocusTraversalOrder), findsOneWidget);
      final order = tester
          .widget<FocusTraversalOrder>(_above('row 2', FocusTraversalOrder))
          .order;
      expect((order as NumericFocusOrder).order, 2);
      await tester.pumpWidget(_wsHost());
      expect(_above('row 2', FocusTraversalOrder), findsNothing);
    });

    testWidgets('addSemanticIndexes reaches the mounted items', (tester) async {
      await tester.pumpWidget(_wsHost());
      expect(_semanticIndex(tester, 'row 2'), 2);
      await tester.pumpWidget(_wsHost(addSemanticIndexes: false));
      expect(_semanticIndex(tester, 'row 2'), isNull);
      await tester.pumpWidget(_wsHost());
      expect(_semanticIndex(tester, 'row 2'), 2);
    });

    testWidgets('semanticIndexOffset reaches the mounted items', (
      tester,
    ) async {
      await tester.pumpWidget(_wsHost());
      expect(_semanticIndex(tester, 'row 2'), 2);
      final builds = _rowBuilds;
      await tester.pumpWidget(_wsHost(semanticIndexOffset: 10));
      expect(_semanticIndex(tester, 'row 2'), 12);
      // Only the wrappers changed: the rows rebuilt, keeping their state.
      expect(_rowBuilds, greaterThan(builds));
    });

    testWidgets('a semanticIndexCallback reaches the mounted items', (
      tester,
    ) async {
      await tester.pumpWidget(_wsHost());
      expect(_semanticIndex(tester, 'row 3'), 3);
      final state = tester.state(find.byType(_WsRow).at(3));
      int? half(Widget widget, int index) => index.isEven ? index ~/ 2 : null;
      await tester.pumpWidget(_wsHost(semanticIndexCallback: half));
      expect(_semanticIndex(tester, 'row 2'), 1);
      expect(_semanticIndex(tester, 'row 3'), isNull);
      await tester.pumpWidget(_wsHost());
      expect(_semanticIndex(tester, 'row 3'), 3);
      // A new callback changes the index, not the rows.
      expect(tester.state(find.byType(_WsRow).at(3)), same(state));
    });

    testWidgets('addRepaintBoundaries reaches the mounted items', (
      tester,
    ) async {
      // The repaint boundaries above the row's text, up to the list.
      int boundaries() {
        var count = 0;
        RenderObject? node = tester.renderObject(find.text('row 2'));
        while (node != null && node is! RenderSliver) {
          if (node.isRepaintBoundary) count++;
          node = node.parent;
        }
        return count;
      }

      await tester.pumpWidget(_wsHost());
      final before = boundaries();
      await tester.pumpWidget(_wsHost(addRepaintBoundaries: false));
      expect(boundaries(), before - 1);
      await tester.pumpWidget(_wsHost());
      expect(boundaries(), before);
    });

    testWidgets('addAutomaticKeepAlives reaches the mounted items', (
      tester,
    ) async {
      await tester.pumpWidget(_wsHost());
      expect(_above('row 2', AutomaticKeepAlive), findsOneWidget);
      await tester.pumpWidget(_wsHost(addAutomaticKeepAlives: false));
      expect(_above('row 2', AutomaticKeepAlive), findsNothing);
    });

    testWidgets('the mount pacing settings keep the mounted items', (
      tester,
    ) async {
      await tester.pumpWidget(_wsHost());
      final state = tester.state<State>(find.byType(_WsRow).at(2));
      final builds = _rowBuilds;
      // The list times its rows itself, with no wrapper per row: no setting
      // of a pacing that stays changes the rows' shape or builds them again.
      for (final host in [
        _wsHost(mountBudgetIncludesLayout: true),
        _wsHost(mountBudgetIncludesLayout: true, chunkedMountBudget: 4),
        _wsHost(
          mountBudgetIncludesLayout: true,
          chunkedMountBudget: 4,
          mountTimeBudget: const Duration(milliseconds: 4),
        ),
        _wsHost(),
      ]) {
        await tester.pumpWidget(host);
        expect(tester.takeException(), isNull);
      }
      expect(_rowBuilds, builds);
      expect(tester.state<State>(find.byType(_WsRow).at(2)), same(state));
    });

    testWidgets('unchanged settings rebuild nothing', (tester) async {
      await tester.pumpWidget(_wsHost(semanticIndexCallback: _semanticIndexOf));
      final builds = _rowBuilds;
      await tester.pumpWidget(_wsHost(semanticIndexCallback: _semanticIndexOf));
      expect(_rowBuilds, builds);
    });
  });

  group('element regressions', () {
    final all = [for (var i = 0; i < 100; i++) 'r$i'];

    testWidgets(
      'an inherited change in the same frame as new data is not lost',
      (tester) async {
        MzSliverChildDelegate data() => testIndexed(
          itemCount: all.length,
          idAt: (i) => all[i],
          extentAt: (_) => 40,
          revisionAt: (_) => 0,
          itemBuilder: (c, i) => Text('${all[i]} ${_Tint.of(c)}'),
          dataVersion: Object(),
        );
        await tester.pumpWidget(_erHost(data()));
        expect(find.text('r0 a'), findsOneWidget);
        await tester.pumpWidget(_erHost(data(), tint: 'b'));
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.text('r0 a'), findsNothing);
        expect(find.text('r0 b'), findsOneWidget);
      },
    );

    testWidgets('parked rows are released even if the parent rebuilds', (
      tester,
    ) async {
      final disposed = <String>[];
      MzSliverChildDelegate data(List<String> ids) => testIndexed(
        itemCount: ids.length,
        idAt: (i) => ids[i],
        extentAt: (_) => 40,
        itemBuilder: (_, i) => _Disposing(ids[i], disposed),
        dataVersion: Object(),
      );
      await tester.pumpWidget(
        _erHost(data(all), placeholders: true, budget: 3),
      );
      await tester.pumpAndSettle();
      final d2 = data(all.sublist(10));
      await tester.pumpWidget(_erHost(d2, placeholders: true, budget: 3));
      expect(disposed, isEmpty);
      // Parent rebuilds (same data) in the frame the release callback fires.
      await tester.pumpWidget(_erHost(d2, placeholders: true, budget: 3));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(disposed.toSet(), {for (var i = 0; i < 10; i++) 'r$i'});
    });

    testWidgets(
      'up-arrow traversal after an insert uses current item indices',
      (tester) async {
        final nodes = <String, FocusNode>{};
        addTearDown(() {
          for (final node in nodes.values) {
            node.dispose();
          }
        });
        FocusNode node(String id) => nodes.putIfAbsent(id, FocusNode.new);
        MzSliverChildDelegate data(List<String> ids) => testIndexed(
          itemCount: ids.length,
          idAt: (i) => ids[i],
          extentAt: (_) => 40,
          itemBuilder: (_, i) => Focus(
            focusNode: node(ids[i]),
            child: SizedBox(height: 40, child: Text(ids[i])),
          ),
          dataVersion: Object(),
        );
        final ids = all.sublist(0, 8);
        await tester.pumpWidget(_erHost(data(ids)));
        node('r5').requestFocus();
        await tester.pump();
        node('r5').focusInDirection(TraversalDirection.up); // warms the cache
        await tester.pump();
        expect(node('r4').hasFocus, isTrue);
        node('r5').requestFocus();
        await tester.pump();

        final edited = [...ids]..insert(5, 'new');
        await tester.pumpWidget(_erHost(data(edited)));
        node('r5').focusInDirection(TraversalDirection.up);
        await tester.pump();
        expect(nodes.entries.where((e) => e.value.hasFocus).map((e) => e.key), [
          'new',
        ]);
      },
    );

    testWidgets('an arrow key mounts the item it moves to from the data the '
        'list is about to show', (tester) async {
      // Data whose builders read a live source, as an adapter over a live
      // model does: the source changes at once, the list's data on the
      // next build. An arrow key between the two (out of a frame) mounts
      // the item below the viewport from the new data, not past its end.
      final nodes = <String, FocusNode>{};
      addTearDown(() {
        for (final node in nodes.values) {
          node.dispose();
        }
      });
      FocusNode node(String id) => nodes.putIfAbsent(id, FocusNode.new);
      final live = [...all];
      MzSliverChildDelegate data() => testIndexed(
        itemCount: live.length,
        idAt: (i) => live[i],
        extentAt: (_) => 40,
        itemBuilder: (_, i) => Focus(
          focusNode: node(live[i]),
          child: SizedBox(height: 40, child: Text(live[i])),
        ),
        dataVersion: Object(),
      );
      late StateSetter rebuild;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return _erHost(data());
          },
        ),
      );
      // The rows in view and a few past it are built; r15 is not.
      node('r14').requestFocus();
      await tester.pump();
      expect(find.text('r14'), findsOneWidget);
      expect(find.text('r15'), findsNothing);

      live.removeRange(15, live.length);
      rebuild(() {});
      node('r14').focusInDirection(TraversalDirection.down);
      expect(tester.takeException(), isNull);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(node('r14').hasFocus, isTrue);
      expect(find.text('r15'), findsNothing);
    });

    testWidgets('parked rows do not take part in focus traversal', (
      tester,
    ) async {
      final nodes = <String, FocusNode>{};
      addTearDown(() {
        for (final node in nodes.values) {
          node.dispose();
        }
      });
      FocusNode node(String id) => nodes.putIfAbsent(id, FocusNode.new);
      MzSliverChildDelegate data(List<String> ids) => testIndexed(
        itemCount: ids.length,
        idAt: (i) => ids[i],
        extentAt: (_) => 40,
        itemBuilder: (_, i) => Focus(
          focusNode: node(ids[i]),
          child: SizedBox(height: 40, child: Text(ids[i])),
        ),
        dataVersion: Object(),
      );
      await tester.pumpWidget(
        _erHost(data(all), placeholders: true, budget: 3),
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        _erHost(data(all.sublist(10)), placeholders: true, budget: 3),
      );
      node('r11').requestFocus();
      await tester.pump();
      node('r11').previousFocus();
      await tester.pump();
      expect(node('r10').hasFocus, isTrue);
    });

    testWidgets('parked animated rows with semantics do not throw', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      MzSliverChildDelegate data(List<String> ids) => testIndexed(
        itemCount: ids.length,
        idAt: (i) => ids[i],
        extentAt: (_) => 40,
        itemBuilder: (_, i) => SizedBox(
          height: 40,
          child: Row(
            children: [
              Text(ids[i]),
              const SizedBox(width: 20, child: CircularProgressIndicator()),
            ],
          ),
        ),
        dataVersion: Object(),
      );
      await tester.pumpWidget(
        _erHost(data(all), placeholders: true, budget: 3),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpWidget(
        _erHost(data(all.sublist(10)), placeholders: true, budget: 3),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpWidget(
        _erHost(data(all), placeholders: true, budget: 3),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(tester.takeException(), isNull);
      expect(find.text('r0'), findsOneWidget);
      handle.dispose();
    });

    group('parked rows dirtied by an inherited change', () {
      MzSliverChildDelegate data(List<String> ids) => testIndexed(
        itemCount: ids.length,
        idAt: (i) => ids[i],
        extentAt: (_) => 40,
        revisionAt: (_) => 0,
        itemBuilder: (c, i) {
          _Tint.of(c);
          return SizedBox(height: 40, child: Text(ids[i]));
        },
        dataVersion: Object(),
      );

      testWidgets('keep their own content when they return', (tester) async {
        await tester.pumpWidget(
          _erHost(data(all), placeholders: true, budget: 3),
        );
        await tester.pumpAndSettle();
        await tester.pumpWidget(
          _erHost(
            data(all.sublist(5)),
            placeholders: true,
            budget: 3,
            tint: 'b',
          ),
        );
        await tester.pumpWidget(
          _erHost(data(all), placeholders: true, budget: 3, tint: 'b'),
        );
        await tester.pumpAndSettle();
        for (var i = 0; i < 10; i++) {
          expect(find.text('r$i'), findsOneWidget, reason: 'r$i');
        }
      });

      testWidgets('do not build past the end of shorter data', (tester) async {
        await tester.pumpWidget(
          _erHost(data(all), placeholders: true, budget: 3),
        );
        await tester.pumpAndSettle();
        await tester.pumpWidget(
          _erHost(
            data(all.sublist(5, 8)),
            placeholders: true,
            budget: 3,
            tint: 'b',
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('r5'), findsOneWidget);
      });
    });

    testWidgets('parking a row moves focus out of it at once', (tester) async {
      final nodes = <String, FocusNode>{};
      addTearDown(() {
        for (final node in nodes.values) {
          node.dispose();
        }
      });
      FocusNode node(String id) => nodes.putIfAbsent(id, FocusNode.new);
      MzSliverChildDelegate data(List<String> ids) => testIndexed(
        itemCount: ids.length,
        idAt: (i) => ids[i],
        extentAt: (_) => 40,
        itemBuilder: (_, i) => Focus(
          focusNode: node(ids[i]),
          child: SizedBox(height: 40, child: Text(ids[i])),
        ),
        dataVersion: Object(),
      );
      await tester.pumpWidget(
        _erHost(data(all), placeholders: true, budget: 3),
      );
      await tester.pumpAndSettle();
      node('r2').requestFocus();
      await tester.pump();
      expect(node('r2').hasFocus, isTrue);

      // r0..r4 leave the list and are parked; r6 stays mounted.
      await tester.pumpWidget(
        _erHost(data(all.sublist(5)), placeholders: true, budget: 3),
      );
      expect(node('r2').hasFocus, isFalse);
      node('r6').requestFocus();
      await tester.pump();
      expect(node('r6').hasFocus, isTrue);
      await tester.pumpWidget(
        _erHost(data(all.sublist(5)), placeholders: true, budget: 3),
      );
      expect(node('r6').hasFocus, isTrue);
    });

    group('removing the focused row focuses its neighbour', () {
      late Map<String, FocusNode> nodes;
      setUp(() => nodes = {});
      tearDown(() {
        for (final node in nodes.values) {
          node.dispose();
        }
      });
      FocusNode node(String id) =>
          nodes.putIfAbsent(id, () => FocusNode(debugLabel: id));
      // Items named x* have nothing to focus.
      MzSliverChildDelegate data(List<String> ids) => testIndexed(
        itemCount: ids.length,
        idAt: (i) => ids[i],
        extentAt: (_) => 40,
        itemBuilder: (_, i) {
          final row = SizedBox(height: 40, child: Text(ids[i]));
          if (ids[i].startsWith('x')) return row;
          return Focus(focusNode: node(ids[i]), child: row);
        },
        dataVersion: Object(),
      );
      String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

      for (final budget in [null, 3]) {
        final how = budget == null ? 'unmounted' : 'parked';
        testWidgets('the next one, else the previous one ($how)', (
          tester,
        ) async {
          var ids = ['r0', 'r1', 'x2', 'r3', 'r4'];
          await tester.pumpWidget(
            _erHost(data(ids), placeholders: true, budget: budget),
          );
          await tester.pumpAndSettle();
          node('r1').requestFocus();
          await tester.pump();

          // x2 has nothing to focus: r3 takes it.
          ids = ['r0', 'x2', 'r3', 'r4'];
          await tester.pumpWidget(
            _erHost(data(ids), placeholders: true, budget: budget),
          );
          await tester.pump();
          expect(focused(), 'r3');

          node('r4').requestFocus();
          await tester.pump();
          ids = ['r0', 'x2', 'r3'];
          await tester.pumpWidget(
            _erHost(data(ids), placeholders: true, budget: budget),
          );
          await tester.pump();
          expect(focused(), 'r3', reason: 'the last row: the previous one');

          // Several rows go at once: the first one after them that stays.
          ids = ['r0', 'x2', 'r3', 'r5', 'r6'];
          await tester.pumpWidget(
            _erHost(data(ids), placeholders: true, budget: budget),
          );
          await tester.pumpAndSettle();
          node('r0').requestFocus();
          await tester.pump();
          ids = ['r5', 'r6'];
          await tester.pumpWidget(
            _erHost(data(ids), placeholders: true, budget: budget),
          );
          await tester.pump();
          expect(focused(), 'r5');

          // No row left to focus.
          ids = ['x7'];
          await tester.pumpWidget(
            _erHost(data(ids), placeholders: true, budget: budget),
          );
          await tester.pump();
          expect(nodes.values.where((n) => n.hasFocus), isEmpty);
        });
      }

      for (final budget in [null, 3]) {
        final how = budget == null ? 'unmounted' : 'parked';
        testWidgets('not with handsFocusOn off: the owner of the focus moves '
            'it ($how)', (tester) async {
          var ids = ['r0', 'r1', 'r2'];
          await tester.pumpWidget(
            _erHost(
              data(ids),
              placeholders: true,
              budget: budget,
              handsFocusOn: false,
            ),
          );
          await tester.pumpAndSettle();
          node('r1').requestFocus();
          await tester.pump();
          ids = ['r0', 'r2'];
          await tester.pumpWidget(
            _erHost(
              data(ids),
              placeholders: true,
              budget: budget,
              handsFocusOn: false,
            ),
          );
          await tester.pumpAndSettle();
          expect(nodes.values.where((n) => n.hasFocus), isEmpty);
          expect(focused(), isNot('r2'));
        });
      }

      for (final budget in [null, 3]) {
        final how = budget == null ? 'unmounted' : 'parked';
        testWidgets('the next one that stays, far on ($how)', (tester) async {
          // A filter that hides the rest of the focused row's group: the
          // next row it shows is more than a screen on, and the item before
          // it (a group header) has nothing to focus.
          final ids = ['x0', for (var i = 1; i < 200; i++) 'r$i'];
          await tester.pumpWidget(
            _erHost(data(ids), placeholders: true, budget: budget),
          );
          await tester.pumpAndSettle();
          node('r1').requestFocus();
          await tester.pump();
          await tester.pumpWidget(
            _erHost(
              data(['x0', ...ids.skip(90)]),
              placeholders: true,
              budget: budget,
            ),
          );
          await tester.pump();
          expect(focused(), 'r90');
          await tester.pumpAndSettle();
          expect(focused(), 'r90');
        });
      }

      for (final budget in [null, 3]) {
        final how = budget == null ? 'unmounted' : 'parked';
        testWidgets('to a row in view when the next one that stays was never '
            'shown and moves out of view ($how)', (tester) async {
          // The rows after the focused one go up to r40, which the update
          // moves far down (its group now sorts last): it takes the focus
          // as the data changes, and the layout, which drops it before it
          // was ever laid out, gives the focus on to the nearest row it
          // keeps in view.
          final ids = ['x0', for (var i = 1; i < 60; i++) 'r$i'];
          await tester.pumpWidget(
            _erHost(data(ids), placeholders: true, budget: budget),
          );
          await tester.pumpAndSettle();
          node('r1').requestFocus();
          await tester.pump();
          final next = [
            for (var i = 0; i < 60; i++) 'n$i',
            'x0',
            ...ids.skip(40),
          ];
          await tester.pumpWidget(
            _erHost(data(next), placeholders: true, budget: budget),
          );
          await tester.pumpAndSettle();
          final label = focused();
          expect(label, startsWith('n'));
          expect(find.text(label!), findsOneWidget);
          expect(find.text('r40'), findsNothing);
        });
      }

      for (final budget in [null, 3]) {
        final how = budget == null ? 'unmounted' : 'parked';
        testWidgets('to a row in view when the next one that stays was shown '
            'and moves out of view ($how)', (tester) async {
          // r2, on screen (laid out), takes the focus as the data changes,
          // and the update moves it far down (its group now sorts last):
          // the focus goes on to the row the layout shows nearest the place
          // of the row that left, not held unseen by r2.
          final ids = ['x0', for (var i = 1; i < 60; i++) 'r$i'];
          await tester.pumpWidget(
            _erHost(data(ids), placeholders: true, budget: budget),
          );
          await tester.pumpAndSettle();
          node('r1').requestFocus();
          await tester.pump();
          final next = [
            for (var i = 0; i < 60; i++) 'n$i',
            'x0',
            ...ids.skip(2),
          ];
          await tester.pumpWidget(
            _erHost(data(next), placeholders: true, budget: budget),
          );
          await tester.pump();
          expect(focused(), 'n1', reason: 'in the frame of the update');
          await tester.pumpAndSettle();
          expect(focused(), 'n1');
          expect(find.text('n1'), findsOneWidget);
        });

        testWidgets('to a row in view when the next one that stays moves above '
            'the view of a scrolled list ($how)', (tester) async {
          final ids = [for (var i = 0; i < 100; i++) 'r$i'];
          await tester.pumpWidget(
            _erHost(data(ids), placeholders: true, budget: budget),
          );
          await tester.pumpAndSettle();
          tester
              .state<ScrollableState>(find.byType(Scrollable))
              .position
              .jumpTo(1200);
          await tester.pumpAndSettle();
          node('r32').requestFocus();
          await tester.pump();
          // The rows up to r60 go but r31: r61, the next that stays, takes
          // the focus and moves to index 1, above the view (which still
          // starts 1200 down and now shows r90 on).
          final next = ['r31', for (var i = 61; i < 100; i++) 'r$i'];
          await tester.pumpWidget(
            _erHost(data(next), placeholders: true, budget: budget),
          );
          await tester.pumpAndSettle();
          final label = focused();
          expect(label, isNotNull);
          expect(find.text(label!), findsOneWidget, reason: '$label in view');
        });
      }

      for (final shrinks in [false, true]) {
        testWidgets('in a scrolled grid, to a tile in view when the next one '
            'that stays moves above the view${shrinks ? ' (the grid shrinks '
                      'under the offset)' : ''}', (tester) async {
          Widget grid(List<String> ids) => MaterialApp(
            home: SizedBox(
              height: 400,
              child: CustomScrollView(
                slivers: [
                  MzSliver(
                    delegate: data(ids),
                    layout: const MzGridLayout(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        mainAxisExtent: 40,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
          final ids = [for (var i = 0; i < 300; i++) 'r$i'];
          await tester.pumpWidget(grid(ids));
          tester
              .state<ScrollableState>(find.byType(Scrollable))
              .position
              .jumpTo(1200);
          await tester.pumpAndSettle();
          // Rows 30 on show: r90 on.
          node('r96').requestFocus();
          await tester.pump();
          // Two thirds of the tiles before r92 and r97 to r100 go: r101, on
          // screen, takes the focus and moves above the view. When the
          // tiles after it thin out too, the grid ends above the offset,
          // which the viewport corrects in the same frame.
          final next = [
            for (var i = 0; i < 300; i++)
              if (i % 3 == 0 && i < 92 ||
                  i == 101 ||
                  i > 200 && (!shrinks || i % 3 == 0))
                'r$i',
          ];
          await tester.pumpWidget(grid(next));
          expect(
            focused(),
            isNot('r101'),
            reason: 'in the frame of the update',
          );
          await tester.pumpAndSettle();
          final label = focused();
          expect(label, isNotNull);
          expect(label, isNot('r101'));
          expect(find.text(label!), findsOneWidget, reason: '$label in view');
        });
      }

      testWidgets('in a grouped list, to the row of its group that stays', (
        tester,
      ) async {
        // A filter hides the focused row and the rest of its group up to a
        // row more than a screen on. The group's header, focusable and just
        // before it, is no row: the row takes it.
        MzSliverChildDelegate grouped(List<String> ids) => testIndexed(
          itemCount: ids.length,
          idAt: (i) => ids[i],
          kindAt: (i) =>
              ids[i].startsWith('h') ? TestRowKind.header : TestRowKind.item,
          sectionIdAt: (i) {
            if (ids[i].startsWith('h')) return null;
            for (var j = i; j >= 0; j--) {
              if (ids[j].startsWith('h')) return ids[j];
            }
            return null;
          },
          extentAt: (_) => 40,
          itemBuilder: (_, i) {
            final row = SizedBox(height: 40, child: Text(ids[i]));
            return Focus(focusNode: node(ids[i]), child: row);
          },
          dataVersion: Object(),
        );
        final ids = [
          'h0',
          for (var i = 1; i < 100; i++) 'r$i',
          'h1',
          for (var i = 101; i < 200; i++) 'r$i',
        ];
        await tester.pumpWidget(_erHost(grouped(ids)));
        await tester.pumpAndSettle();
        node('r1').requestFocus();
        await tester.pump();
        // Every other row in the first group goes but r60.
        final next = ['h0', 'r60', ...ids.skip(100)];
        await tester.pumpWidget(_erHost(grouped(next)));
        await tester.pumpAndSettle();
        expect(focused(), 'r60');
      });

      testWidgets('to a header only when no row can take it', (tester) async {
        MzSliverChildDelegate grouped(List<String> ids) => testIndexed(
          itemCount: ids.length,
          idAt: (i) => ids[i],
          kindAt: (i) =>
              ids[i].startsWith('h') ? TestRowKind.header : TestRowKind.item,
          sectionIdAt: (i) {
            if (ids[i].startsWith('h')) return null;
            for (var j = i; j >= 0; j--) {
              if (ids[j].startsWith('h')) return ids[j];
            }
            return null;
          },
          extentAt: (_) => 40,
          itemBuilder: (_, i) => Focus(
            focusNode: node(ids[i]),
            child: SizedBox(height: 40, child: Text(ids[i])),
          ),
          dataVersion: Object(),
        );
        await tester.pumpWidget(
          _erHost(grouped(['h0', 'r1', 'r2', 'h1', 'r4'])),
        );
        node('r1').requestFocus();
        await tester.pump();
        // Its group's other row and the next group's row go: the header.
        await tester.pumpWidget(_erHost(grouped(['h0', 'r2', 'h1'])));
        await tester.pump();
        expect(focused(), 'r2', reason: 'a row first');
        await tester.pumpWidget(_erHost(grouped(['h0', 'h1'])));
        await tester.pump();
        expect(focused(), 'h1');
      });

      testWidgets('from a node inside the row, to the next row', (
        tester,
      ) async {
        MzSliverChildDelegate nested(List<String> ids) => testIndexed(
          itemCount: ids.length,
          idAt: (i) => ids[i],
          extentAt: (_) => 40,
          itemBuilder: (_, i) => Focus(
            focusNode: node(ids[i]),
            child: Focus(
              focusNode: node('${ids[i]} field'),
              child: SizedBox(height: 40, child: Text(ids[i])),
            ),
          ),
          dataVersion: Object(),
        );
        await tester.pumpWidget(_erHost(nested(['r0', 'r1', 'r2'])));
        node('r1 field').requestFocus();
        await tester.pump();
        await tester.pumpWidget(_erHost(nested(['r0', 'r2'])));
        await tester.pump();
        expect(focused(), 'r2');
      });

      testWidgets('to the first node that takes the focus in a row', (
        tester,
      ) async {
        // Shortcuts (or any Focus that takes no focus) wraps each row's node.
        MzSliverChildDelegate wrapped(List<String> ids) => testIndexed(
          itemCount: ids.length,
          idAt: (i) => ids[i],
          extentAt: (_) => 40,
          itemBuilder: (_, i) => Shortcuts(
            shortcuts: const {},
            child: Focus(
              focusNode: node(ids[i]),
              child: SizedBox(height: 40, child: Text(ids[i])),
            ),
          ),
          dataVersion: Object(),
        );
        await tester.pumpWidget(_erHost(wrapped(['r0', 'r1', 'r2'])));
        node('r1').requestFocus();
        await tester.pump();
        await tester.pumpWidget(_erHost(wrapped(['r0', 'r2'])));
        await tester.pump();
        expect(focused(), 'r2');
      });

      testWidgets('not when it scrolls out of the list', (tester) async {
        final ids = [for (var i = 0; i < 100; i++) 'r$i'];
        await tester.pumpWidget(_erHost(data(ids)));
        await tester.pumpAndSettle();
        node('r1').requestFocus();
        await tester.pump();
        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, -2000),
        );
        await tester.pumpAndSettle();
        expect(find.text('r1'), findsNothing);
        expect(nodes.values.where((n) => n.hasFocus), isEmpty);
      });

      testWidgets('nor to a row focused before it when it scrolls out', (
        tester,
      ) async {
        // The focus history of the scope still names r9, on screen: the
        // focus manager gave it the focus back, as if the user moved there.
        final ids = [for (var i = 0; i < 100; i++) 'r$i'];
        await tester.pumpWidget(_erHost(data(ids)));
        await tester.pumpAndSettle();
        node('r9').requestFocus();
        await tester.pump();
        node('r0').requestFocus();
        await tester.pump();
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -100));
        await tester.pumpAndSettle();
        expect(find.text('r0'), findsNothing);
        expect(find.text('r9'), findsOneWidget);
        expect(nodes.values.where((n) => n.hasFocus), isEmpty);
      });

      testWidgets('nor away from a row that asked for it in the frame it '
          'scrolls out', (tester) async {
        // In the frame r1 scrolls out, r5 asks for the focus before the
        // layout (a view moving the focus to the row a key went to). r1
        // leaving must not take the focus from r5.
        final controller = ScrollController();
        addTearDown(controller.dispose);
        var grab = false;
        final ids = [for (var i = 0; i < 100; i++) 'r$i'];
        Widget host() => MaterialApp(
          home: SizedBox(
            height: 400,
            child: Builder(
              builder: (context) {
                if (grab) node('r5').requestFocus();
                return CustomScrollView(
                  controller: controller,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                  slivers: [MzSliver(delegate: data(ids))],
                );
              },
            ),
          ),
        );
        await tester.pumpWidget(host());
        node('r1').requestFocus();
        await tester.pump();
        grab = true;
        controller.jumpTo(100);
        await tester.pumpWidget(host());
        await tester.pump();
        expect(find.text('r1'), findsNothing);
        expect(focused(), 'r5');
      });

      testWidgets('not when the focus is outside the list', (tester) async {
        final outside = FocusNode(debugLabel: 'outside');
        addTearDown(outside.dispose);
        Widget host(List<String> ids) => MaterialApp(
          home: Column(
            children: [
              Focus(focusNode: outside, child: const SizedBox(height: 10)),
              SizedBox(
                height: 300,
                child: CustomScrollView(
                  slivers: [MzSliver(delegate: data(ids))],
                ),
              ),
            ],
          ),
        );
        await tester.pumpWidget(host(['r0', 'r1', 'r2']));
        outside.requestFocus();
        await tester.pump();
        await tester.pumpWidget(host(['r0', 'r2']));
        await tester.pump();
        expect(focused(), 'outside');
      });
    });

    testWidgets('a placeholder that becomes a header is not measured', (
      tester,
    ) async {
      // Off-screen rows mounted over the mount budget show an empty
      // placeholder until promoted. One that turns into a header meanwhile
      // must not leave its empty size behind as the header's extent.
      final controller = ScrollController();
      addTearDown(controller.dispose);
      var sections = false;
      var version = 0;
      TestRowKind kindAt(int i) =>
          sections && i % 10 == 0 ? TestRowKind.header : TestRowKind.item;
      String? sectionAt(int i) =>
          sections && i % 10 != 0 ? 'r${i - i % 10}' : null;
      Widget host() => MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 400,
            child: CustomScrollView(
              controller: controller,
              scrollCacheExtent: const ScrollCacheExtent.pixels(800),
              slivers: [
                MzSliver(
                  pacing: MzMountPacing(
                    chunkedMountBudget: 1,
                    placeholderBuilder: (_, _) => const SizedBox.shrink(),
                  ),
                  delegate: testIndexed(
                    itemCount: 300,
                    idAt: (i) => 'r$i',
                    kindAt: kindAt,
                    sectionIdAt: sectionAt,
                    extentAt: (_) => 40,
                    itemBuilder: (_, i) =>
                        SizedBox(height: 40, child: Text('r$i')),
                    dataVersion: ++version,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpWidget(host());
      sections = true;
      await tester.pumpWidget(host());
      // Scrolled away before the placeholders are promoted.
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(controller.position.maxScrollExtent, 300 * 40.0 - 400);
      expect(tester.takeException(), isNull);
    });
  });
}
