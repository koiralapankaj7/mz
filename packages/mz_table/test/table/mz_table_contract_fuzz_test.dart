import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/filtering/mz_filter_row.dart';
import 'package:mz_table/src/filtering/mz_typed_filter_box.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/clipboard_harness.dart';
import '../support/edit_harness.dart';
import '../support/fuzz_seeds.dart';
import '../support/perf_harness.dart' show measureFrame;
import '../support/table_harness.dart';

void main() {
  group('mz table contract fuzz', () {
    for (final profile in _profiles) {
      testWidgets(
        'contract fuzz: $profile',
        (tester) async {
          tester.view
            ..physicalSize = const Size(800, 600)
            ..devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final failures = <String, List<int>>{};
          final reports = <String>[];
          final seeds = fuzzSeeds(profile.seeds, first: profile.first);
          for (final seed in seeds) {
            final random = Random(seed);
            final cfg = _Config.of(random, profile);
            var steps = _stepsOf(random, profile, cfg, _stepCount);
            if (_only case final only?) {
              steps = [
                for (final s in steps)
                  if (only.contains(s.n)) s,
              ];
            }
            final v = await _play(tester, profile, cfg, steps);
            if (v == null) continue;
            // An exception may leave the framework's statics in a bad state
            // (an action's isEnabled that threw): when a fresh table fails
            // now, no later seed is trusted.
            final broken =
                v.code == 'exception' &&
                await _play(tester, profile, cfg, const []) != null;
            if (broken) {
              (failures[v.code] ??= []).add(seed);
              reports.add(
                '${v.code}: seed $seed ($cfg)\n  fails: $v\n  steps: $steps\n'
                '  (the run stops here: a fresh table fails after it)',
              );
              break;
            }
            final first = !failures.containsKey(v.code);
            (failures[v.code] ??= []).add(seed);
            if (!first) continue;
            final (fewest, shrunk) = await _shrink(
              tester,
              profile,
              cfg,
              steps,
              v,
            );
            reports.add(
              '${v.code}: seed $seed ($cfg)\n'
              '  fails: $v\n'
              '  steps: $steps\n'
              '  fewest steps (${fewest.length}): $fewest\n'
              '    -> $shrunk\n'
              '  run again: FUZZ_SEED=$seed flutter test '
              'test/table/mz_table_contract_fuzz_test.dart',
            );
          }
          if (Platform.environment['FUZZ_COVERAGE'] != null) {
            // ignore: avoid_print, the numbers are the result
            print('REACHED $profile: $_reached');
          }
          _reached.clear();
          if (failures.isNotEmpty) {
            final summary = [
              for (final MapEntry(:key, :value) in failures.entries)
                '$key: ${value.length} of ${seeds.length} seeds ($value)',
            ];
            // ignore: avoid_print, the numbers are the result
            print(
              'CONTRACT FUZZ $profile\n${summary.join('\n')}\n'
              '${reports.join('\n')}',
            );
            fail('$profile: ${summary.join('; ')}\n${reports.join('\n')}');
          }
        },
        semanticsEnabled: profile.screenReader,
        timeout: _timeout,
      );
    }
    _keyPointersProfile();
  });

  group('mz table screen state fuzz', () {
    _groupedAndColumns();
    for (final seed in fuzzSeeds(40)) {
      testWidgets('seed $seed: an open menu or tip follows its record', (
        tester,
      ) async {
        final random = Random(seed);
        final clipboard = TestClipboard()..install(tester);
        late StateSetter rebuild;
        var next = 100;
        var ids = [for (var i = 0; i < 4 + random.nextInt(6); i++) i];
        final status = <int, String>{};
        String tipOf(int id) => 'tip $id ${status[id] ?? 'open'}';
        final acted = <int>[];
        final material = random.nextBool();
        await pumpApp(
          tester,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 500,
              child: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  final list = ids;
                  return MzTable.builder(
                    rowCount: list.length,
                    rowKey: (i) => list[i],
                    indexOfRowKey: (key) => list.indexOf(key as int),
                    columns: [
                      MzColumn(
                        id: 'a',
                        width: const MzColumnWidth.fixed(clipColumnWidth),
                        text: (i) => 'a${list[i]}',
                      ),
                      MzColumn(
                        id: 'b',
                        width: const MzColumnWidth.fixed(clipColumnWidth),
                        text: (i) => 'b${list[i]}',
                        tooltip: (i) => tipOf(list[i]),
                      ),
                    ],
                    itemExtent: 30,
                    clipboard: const MzTableClipboard(),
                    tooltips: const MzCellTooltips(waitDuration: Duration.zero),
                    rowSwiping: MzRowSwiping(
                      end: [
                        MzSwipeAction(
                          label: 'Act',
                          onPressed: (index) => acted.add(ids[index]),
                        ),
                      ],
                    ),
                    contextMenuBuilder: (context, details) => material
                        ? MzTableMaterialContextMenu.popup(details: details)
                        : MzTableContextMenu(details: details),
                  );
                },
              ),
            ),
          ),
        );
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(390, 590));
        for (var round = 0; round < 4; round++) {
          final at = random.nextInt(ids.length);
          final id = ids[at];
          final menu = random.nextBool();
          final change = _Change.values[random.nextInt(_Change.values.length)];
          final log =
              'seed $seed round $round: ${menu ? 'menu' : 'tip'} on '
              'record $id (row $at of $ids), $change';
          if (menu) {
            await mouse.moveTo(clipCellCenter(tester, at, 1));
            await clipTap(
              tester,
              at,
              0,
              buttons: kSecondaryButton,
              kind: PointerDeviceKind.mouse,
            );
            await tester.pumpAndSettle();
            expect(find.text('Act'), findsOneWidget, reason: log);
          } else {
            await mouse.moveTo(clipCellCenter(tester, at, 1));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 50));
            expect(find.text(tipOf(id)), findsOneWidget, reason: log);
          }
          rebuild(() {
            final others = [
              for (final other in ids)
                if (other != id) other,
            ];
            ids = switch (change) {
              _Change.insertAbove => [
                ...ids,
              ]..insert(random.nextInt(at + 1), next++),
              _Change.insertBelow => [...ids]..insert(at + 1, next++),
              _Change.removeOther when others.isNotEmpty => [
                ...ids,
              ]..remove(others[random.nextInt(others.length)]),
              _Change.removeIt when ids.length > 1 => others,
              _Change.reverse => ids.reversed.toList(),
              _ => ids,
            };
            if (change == _Change.value) status[id] = 'closed $round';
          });
          await tester.pump();
          final gone = !ids.contains(id);
          if (menu) {
            if (gone) {
              await tester.pumpAndSettle();
              expect(find.text('Act'), findsNothing, reason: '$log: gone');
            } else if (random.nextBool()) {
              acted.clear();
              await tester.tap(find.text('Act'));
              await tester.pumpAndSettle();
              expect(acted, [id], reason: log);
            } else {
              clipboard.text = null;
              await tester.tap(find.text('Copy'));
              await tester.pumpAndSettle();
              expect(clipboard.text, 'a$id\tb$id', reason: log);
            }
          } else {
            await tester.pump(const Duration(milliseconds: 300));
            await tester.pump();
            // A bubble says only what a record says now: the record it
            // showed for (found again by its key), or the one that came under
            // the resting mouse (its own tip, as the pointer entered it);
            // never the old words, never a gone record's.
            final allowed = {
              if (!gone) tipOf(id),
              if (at < ids.length) tipOf(ids[at]),
            };
            final shown = find.textContaining(RegExp('^tip ')).evaluate();
            for (final text in shown.map((e) => (e.widget as Text).data)) {
              expect(allowed, contains(text), reason: '$log: stale "$text"');
            }
            if (change == _Change.value || change == _Change.insertBelow) {
              expect(find.text(tipOf(id)), findsOneWidget, reason: log);
            }
          }
          // The mouse leaves; any menu closes.
          await mouse.moveTo(const Offset(390, 590));
          await tester.tapAt(const Offset(390, 590));
          await tester.pumpAndSettle();
        }
      });
    }
  });
}

const _rowHeight = 30.0;

/// The table's own view: the box table, or the sliver form's scroll view.
const ValueKey<String> _viewKey = ValueKey('fuzz table');

/// Steps per seed.
const _stepCount = 24;

/// How long one profile's seeds may run.
const _timeout = Timeout(Duration(minutes: 20));
const _columnWidth = 100.0;
const _tableSize = Size(420, 260);

/// Two rows past each end of the view (kept small for speed; the rows
/// there are checked as the rows on screen are).
const _cacheExtent = 60.0;
const _colIds = ['c0', 'c1', 'c2', 'c3', 'c4', 'c5'];

/// The columns built by `cellBuilder` with widget cells: c4 stateful, c5
/// stateless.
const _widgetColumns = {'c4', 'c5'};

/// Columns the user may edit.
const _editable = {'c0', 'c1', 'c2', 'c3'};

/// What the seeds reached (user folds, drops, widget cells and detail
/// areas checked), printed per profile with `FUZZ_COVERAGE=1`.
final _reached = <String, int>{};
void _reach(String what) => _reached[what] = (_reached[what] ?? 0) + 1;

/// Only these steps (by number) of the seed run: to replay the fewest
/// steps a failure printed (`FUZZ_STEPS=3,7 FUZZ_SEED=12`).
final Set<int>? _only = switch (Platform.environment['FUZZ_STEPS']) {
  final String list => {for (final n in list.split(',')) int.parse(n)},
  null => null,
};

// ---------------------------------------------------------------------------
// The app
// ---------------------------------------------------------------------------

class _Rec {
  _Rec(this.id) : group = id % 3;
  final int id;

  /// Its group, with grouped rows (the app's; a drag moves it).
  int group;
  final values = <String, String>{};
  @override
  String toString() => 'r$id';
}

/// How the app hands its rows over: `MzTable.builder` (`builder`), a new
/// delegate each build (`delegate`), or one `Listenable` delegate.
enum _Rows { builder, delegate, listenable }

/// The rows' shape: flat, in groups (a group row before each group's
/// records), a tree (every fourth record a branch over the records that
/// follow it), or flat with a custom row (a banner, no key) after every
/// record whose id is a multiple of 5, so banners move with their records.
enum _Shape { flat, grouped, tree, banners }

/// A banner row after record [after] (a custom row).
class _Banner {
  const _Banner(this.after);
  final int after;
  @override
  String toString() => 'banner $after';
}

/// A group row of grouped rows: group [group] of [count] records.
class _G {
  const _G(this.group, this.count, {required this.collapsed});
  final int group;
  final int count;
  final bool collapsed;
  Object get key => 'g$group';
  @override
  String toString() => 'G$group';
}

enum _Edit { none, cell, batch }

/// The footer: none, cells the app builds, or totals in a map the app
/// changes in place.
enum _Footer { none, cells, totals }

/// One seed's app.
class _Config {
  _Config({
    required this.rows,
    required this.versioned,
    required this.columnsInField,
    required this.keyed,
    required this.edit,
    required this.selection,
    required this.filters,
    required this.appController,
    required this.count,
    required this.stagedInPlace,
    required this.disables,
    this.shape = _Shape.flat,
    this.details = false,
    this.widgetCells = false,
    this.drags = false,
    this.sliver = false,
    this.header = false,
    this.footer = _Footer.none,
    this.sorting = false,
    this.clipboard = false,
    this.merges = false,
  });

  factory _Config.of(Random random, _Profile p) {
    var rows = _Rows.values[random.nextInt(_Rows.values.length)];
    var columnsInField = random.nextBool();
    var versioned = random.nextBool();
    var edit = _Edit.values[random.nextInt(3)];
    var keyed = random.nextInt(4) != 0;
    var selection = random.nextInt(3) == 0;
    var filters = random.nextInt(3) == 0;
    var appController = random.nextBool();
    final count = 4 + random.nextInt(30);
    // Some rows disabled by a row style written in build.
    var disables = random.nextBool();
    // The app's own wiring around the table (audit 9: the main profile
    // mixes every trigger): the sliver form, app-built header and footer
    // cells, footer totals changed in place, a header sort, paste.
    var sliver = random.nextInt(3) == 0;
    var header = random.nextBool();
    var footer = _Footer.values[random.nextInt(_Footer.values.length)];
    final sorting = random.nextInt(3) == 0;
    final clipboardAny = random.nextInt(3) == 0;
    var stagedInPlace = random.nextBool();
    var widgetCells = p.widgetCells || random.nextInt(4) == 0;
    var details = p.details || random.nextInt(5) == 0;
    if (p.staleBuilder) {
      rows = _Rows.builder;
      versioned = false;
    }
    if (p.appBuilders) {
      header = true;
      footer = random.nextBool() ? _Footer.cells : _Footer.totals;
      details = true;
      sliver = random.nextBool();
    }
    if (p.widgetsVersioned) {
      rows = _Rows.builder;
      versioned = true;
      widgetCells = true;
    }
    if (p.stagedInPlace) {
      edit = _Edit.batch;
      stagedInPlace = true;
      // A row style written in build makes the rows read their cells again
      // and hides A8C-6.
      disables = false;
    }
    if (p.groupSelection) {
      selection = true;
      rows = random.nextBool() ? _Rows.delegate : _Rows.listenable;
    }
    if (p.cancel) {
      appController = true;
      if (edit == _Edit.none) edit = _Edit.cell;
    }
    if (p.columnLeavesOwnDraft) {
      appController = false;
      if (edit == _Edit.none) edit = _Edit.cell;
      columnsInField = true;
      if (rows == _Rows.builder) versioned = true;
    }
    if (p.appFilterDrafts) {
      appController = true;
      filters = true;
    }
    if (p.selectAllDisabled) {
      selection = true;
      disables = true;
    }
    if (p.newDelegateEachBuild) {
      rows = _Rows.delegate;
      columnsInField = true;
    }
    if (p.filterRowRebuild) {
      filters = true;
      columnsInField = true;
    }
    if (p.clickAwayFromHiddenEdit) {
      selection = true;
      appController = true;
      if (edit == _Edit.none) edit = _Edit.cell;
    }
    if (p.keptEditRowRebuild) {
      if (edit == _Edit.none) edit = _Edit.cell;
      columnsInField = true;
    }
    if (p.merges case final held?) {
      // Merged cells over kept columns (H10-1): a builder with a held
      // dataVersion (a value edit keeps order, kinds and heights), or
      // with none.
      rows = _Rows.builder;
      versioned = held;
      columnsInField = true;
    }
    var clipboard = clipboardAny;
    if (p.pasteDuringRebuild) {
      clipboard = true;
      appController = random.nextBool();
    }
    if (p.shape != _Shape.flat && rows == _Rows.builder) {
      // Grouped, tree and banner rows come from a delegate (`groupRowOf`,
      // `treeAt`, `rowKindAt`): one made each build, as a builder's.
      rows = _Rows.values[1 + count % 2];
    }
    // Staged values, selection, details, branches and drags follow rows by
    // key.
    if (edit == _Edit.batch ||
        selection ||
        details ||
        p.groupDrags ||
        p.shape == _Shape.tree) {
      keyed = true;
    }
    return _Config(
      rows: rows,
      versioned: rows == _Rows.builder && versioned,
      columnsInField: columnsInField,
      keyed: keyed,
      edit: edit,
      selection: selection,
      filters: filters,
      appController: appController,
      count: count,
      stagedInPlace: edit == _Edit.batch && stagedInPlace,
      disables: disables,
      shape: p.shape,
      details: details,
      widgetCells: widgetCells,
      drags: p.groupDrags,
      sliver: sliver,
      header: header,
      footer: footer,
      sorting: sorting,
      clipboard: clipboard,
      merges: p.merges != null,
    );
  }

  final _Rows rows;
  final bool versioned;
  final bool columnsInField;
  final bool keyed;
  final _Edit edit;
  final bool selection;
  final bool filters;
  final bool appController;
  final int count;
  final bool stagedInPlace;
  final bool disables;
  final _Shape shape;
  final bool details;
  final bool widgetCells;
  final bool drags;

  /// `MzSliverTable` in a `CustomScrollView` (what collection_view uses).
  final bool sliver;

  /// Header cells built by the app (a method tear-off reading its state).
  final bool header;
  final _Footer footer;

  /// A header tap sorts (the app applies it).
  final bool sorting;

  /// Ctrl+V pastes (the app applies it).
  final bool clipboard;

  /// Column c1 spans rows by value (`MzColumn.spanRows`); its records
  /// share values in runs.
  final bool merges;

  /// Keys may go on and off: no feature but cell editing (keys added or
  /// dropped while an edit is open) follows rows by key.
  bool get keysToggle =>
      edit != _Edit.batch && !selection && !details && !drags && !tree;

  bool get grouped => shape == _Shape.grouped;
  bool get tree => shape == _Shape.tree;
  bool get banners => shape == _Shape.banners;

  @override
  String toString() =>
      '${rows.name}${versioned ? '+dataVersion' : ''}, '
      'columns ${columnsInField ? 'in a field' : 'written in build'}, '
      '${keyed ? 'keyed' : 'unkeyed'}, edit ${edit.name}'
      '${stagedInPlace ? ' (staged in place)' : ''}, '
      '${disables ? 'disabled rows, ' : ''}'
      '${selection ? 'selection, ' : ''}${filters ? 'filters, ' : ''}'
      '${appController ? "app's controller" : "table's own controller"}, '
      '${shape == _Shape.flat ? '' : '${shape.name}, '}'
      '${details ? 'details, ' : ''}${widgetCells ? 'widget cells, ' : ''}'
      '${drags ? 'drags, ' : ''}${sliver ? 'sliver, ' : ''}'
      '${header ? 'app header cells, ' : ''}'
      '${footer == _Footer.none ? '' : 'footer ${footer.name}, '}'
      '${sorting ? 'header sort, ' : ''}${clipboard ? 'paste, ' : ''}'
      '${merges ? 'c1 spans rows, ' : ''}'
      '$count records';
}

/// The app's rows as a delegate reads them: its [_App.entries] (records,
/// and group rows with grouped rows), each data row's place in a tree.
mixin _AppRows on MzTableDelegate {
  _App get app;
  @override
  int get rowCount => app.entries.length;
  @override
  MzTableRowKind rowKindAt(int index) => switch (app.entries[index]) {
    _G() => const MzTableRowKind.group(level: 0),
    _Banner() => MzTableRowKind.custom,
    _ => MzTableRowKind.row,
  };
  @override
  Widget? buildSpecialRow(
    BuildContext context,
    int index,
    MzTableRowKind kind,
  ) => app.bannerAt(index);
  @override
  Object? rowKey(int index) => !app.keyed
      ? null
      : switch (app.entries[index]) {
          final _G g => g.key,
          final _Rec r => r.id,
          _ => null,
        };
  @override
  int? indexOfRowKey(Object key) => switch (app.keyed) {
    true when app.indexOfId(key) >= 0 => app.indexOfId(key),
    _ => null,
  };
  @override
  int? groupRowOf(int index) => app.groupRows[index];
  @override
  MzTableGroup? groupAt(int index) => switch (app.entries[index]) {
    final _G g => MzTableGroup(
      key: g.key,
      columnId: 'c0',
      value: app.groupLabel(g),
      depth: 0,
      count: g.count,
      collapsed: g.collapsed,
      selected: app.cfg.selection ? app.groupSelected(g) : false,
    ),
    _ => null,
  };
  @override
  MzTreeNode? treeAt(int index) => switch (app.entries[index]) {
    final _Rec r => app.nodes[r.id],
    _ => null,
  };
}

/// A delegate made in each build, as a `SliverChildBuilderDelegate`.
class _NewRows extends MzTableDelegate with _AppRows {
  _NewRows(this.app);
  @override
  final _App app;
}

/// One delegate for the table's life that notifies when the app's rows
/// change, as a `ListenableBuilder`'s listenable.
class _NotifyingRows extends MzTableDelegate with ChangeNotifier, _AppRows {
  _NotifyingRows(this.app);
  @override
  final _App app;
  void changed() => notifyListeners();
}

/// A stateful widget cell: its State keeps the column it was made for, so
/// a State that moved to another column shows.
class _StatefulCell extends StatefulWidget {
  const _StatefulCell(this.column, this.row, this.text);
  final String column;
  final int row;
  final String text;
  @override
  State<_StatefulCell> createState() => _StatefulCellState();
}

class _StatefulCellState extends State<_StatefulCell> {
  late final String bornIn = widget.column;
  @override
  Widget build(BuildContext context) => Text(widget.text);
}

/// A stateless widget cell (its element may be reused for another cell).
class _PlainCell extends StatelessWidget {
  const _PlainCell(this.column, this.row, this.text);
  final String column;
  final int row;
  final String text;
  @override
  Widget build(BuildContext context) => Text(text);
}

/// A row's detail area: the row it was built for and that row's record.
class _Detail extends StatelessWidget {
  const _Detail(this.row, this.id, this.label);
  final int row;
  final int? id;

  /// The app's label when it was built (app state a builder reads).
  final int label;
  @override
  Widget build(BuildContext context) =>
      SizedBox(height: _rowHeight, child: Text('detail $id $label'));
}

/// A header or footer cell the app builds: the app's label when it was
/// built.
class _AppCell extends StatelessWidget {
  const _AppCell(this.where, this.label);
  final String where;
  final int label;
  @override
  Widget build(BuildContext context) => Text('$where $label');
}

/// A banner row the app builds: the record it follows.
class _BannerRow extends StatelessWidget {
  const _BannerRow(this.row, this.after);
  final int row;
  final int after;
  @override
  Widget build(BuildContext context) =>
      SizedBox(height: _rowHeight, child: Text('banner $after'));
}

/// What the user typed in an edit: on record [id], column [column].
class _Draft {
  _Draft(this.id, this.column, this.text, this.row, {required this.keyed});
  // A draft opened without keys is its place (ruling 5 on ix1, as
  // `ListView` keeps state by index), keys given later too: [row] stays
  // as rows move, and [id] is the record at it. With keys [id] stays and
  // [row] follows it.
  int id;
  final String column;
  String text;
  int row;
  final bool keyed;
  @override
  String toString() => 'draft(r$id/$column "$text")';

  /// Whether the user typed [text]; else it is the cell's own.
  bool typed = false;
}

class _Violation {
  _Violation(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => '[$code] $message';
}

class _App {
  _App(this.cfg)
    : keyed = cfg.keyed,
      records = [for (var i = 0; i < cfg.count; i++) _Rec(i)],
      nextId = cfg.count {
    relayout();
  }

  final _Config cfg;
  List<_Rec> records;
  int nextId;
  int version = 0;
  bool keyed;

  // Columns: the app's truth, and the list it keeps (in a field) when it
  // keeps one.
  final List<String> order = [..._colIds];
  final hidden = <String>{};
  final minimized = <String>{};
  final removed = <String>{};
  late List<MzColumnNode> kept = buildColumns();

  /// Staged values (batch mode) by record id.
  Map<Object, Map<Object, Object?>> pending = {};

  MzSelectedRows selected = MzSelectedRows.none;
  Map<Object, MzColumnFilterInput> inputs = {};

  /// What each filter box holds.
  final filterText = <String, String>{};

  /// The filter controllers the app took from its table controller.
  final heldFilters = <String, TextEditingController>{};

  _Draft? draft;

  /// App state its builders read (header and footer cells, detail areas),
  /// changed with no other news; the footer totals, a map changed in
  /// place; each group's name.
  int label = 0;
  final totals = <Object, Object?>{'c3': 0};
  final groupNames = <int, String>{};

  /// The sort the header shows.
  List<MzSortKey> sortKeys = const [];

  /// The record and column the user pasted into (the cursor's cell).
  (int, String)? pasteInto;

  /// The first violation a callback saw.
  _Violation? callbackViolation;

  // The rows' shape: the groups in their order, the folded groups, the
  // open branches and details (by record id), the record a drag holds.
  final groupOrder = [0, 1, 2];
  final collapsed = <int>{};
  final expandedRoots = <int>{};
  Set<Object> detailsOpen = {};
  int? dragged;

  /// The rows the table shows, in order: the records, with group rows
  /// (grouped), without the children of closed branches (tree).
  List<Object> entries = const [];

  /// Each row's group row (null outside groups); each record's tree node.
  List<int?> groupRows = const [];
  Map<int, MzTreeNode> nodes = const {};
  Map<Object, int> _index = const {};

  /// Lays the rows out again from [records] and the folds.
  void relayout() {
    final rows = <Object>[];
    final starts = <int?>[];
    final tree = <int, MzTreeNode>{};
    switch (cfg.shape) {
      case _Shape.flat:
        rows.addAll(records);
        starts.addAll(List.filled(records.length, null));
      case _Shape.banners:
        for (final r in records) {
          rows.add(r);
          if (r.id % 5 == 0) rows.add(_Banner(r.id));
        }
        starts.addAll(List.filled(rows.length, null));
      case _Shape.grouped:
        for (final g in groupOrder) {
          final members = [
            for (final r in records)
              if (r.group == g) r,
          ];
          final start = rows.length;
          final folded = collapsed.contains(g);
          rows.add(_G(g, members.length, collapsed: folded));
          starts.add(null);
          if (folded) continue;
          rows.addAll(members);
          starts.addAll(List.filled(members.length, start));
        }
      case _Shape.tree:
        _Rec? root;
        for (final (i, r) in records.indexed) {
          final isRoot = r.id % 4 == 0;
          if (isRoot) root = r;
          final child = !isRoot && root != null;
          tree[r.id] = MzTreeNode(
            depth: child ? 1 : 0,
            hasChildren:
                isRoot && i + 1 < records.length && records[i + 1].id % 4 != 0,
            expanded: isRoot && expandedRoots.contains(r.id),
          );
          if (!child || expandedRoots.contains(root.id)) {
            rows.add(r);
            starts.add(null);
          }
        }
    }
    entries = rows;
    groupRows = starts;
    nodes = tree;
    _index = {
      for (final (i, e) in rows.indexed)
        if (e case _G(:final key)) key: i else if (e is _Rec) e.id: i,
    };
  }

  /// The record of row [index], or null (a group row, past the rows).
  _Rec? recAt(int index) =>
      switch (index < entries.length ? entries[index] : null) {
        final _Rec r => r,
        _ => null,
      };

  int indexOfId(Object key) => _index[key] ?? -1;

  /// Group [g]'s label: its name (the app may rename it).
  String groupLabel(_G g) => groupNames[g.group] ?? '$g';

  /// Whether all, none or some (null) of group [g]'s records are selected:
  /// the app's selection, as its group checkbox shows it.
  bool? groupSelected(_G g) {
    final members = [
      for (final r in records)
        if (r.group == g.group) r.id,
    ];
    final n = members.where(selected.contains).length;
    return n == 0 ? false : (n == members.length ? true : null);
  }

  /// The banner row at [index], built by the app.
  Widget? bannerAt(int index) => switch (entries[index]) {
    _Banner(:final after) => _BannerRow(index, after),
    _ => null,
  };

  /// The header and footer cells the app builds (method tear-offs, the
  /// normal way to write them, equal on every build).
  Widget? headerCell(BuildContext context, MzColumn column) =>
      column.id == 'c1' ? _AppCell('head', label) : null;
  Widget? footerCell(BuildContext context, MzColumn column) =>
      column.id == 'c2' ? _AppCell('foot', label) : null;
  Widget detail(BuildContext context, int index) =>
      _Detail(index, recAt(index)?.id, label);

  /// Text asked of a column for a row that is not a data row (H9-4: a
  /// row read at an index another kind of row holds now).
  final textOnOtherRows = <int>[];

  bool shown(String id) => !removed.contains(id) && !hidden.contains(id);

  /// The text column [id] shows for row [index].
  String textOf(int index, String id) {
    if (index >= entries.length) return '!out of range $index';
    if (entries[index] is _Banner) textOnOtherRows.add(index);
    final r = recAt(index);
    return r == null ? '' : valueOf(r, id);
  }

  /// Record [r]'s text in column [id] (the staged value first).
  String valueOf(_Rec r, String id) =>
      (pending[r.id]?[id] as String?) ??
      r.values[id] ??
      (cfg.merges && id == 'c1' ? 'c1-${r.id ~/ 3}' : '$id-${r.id}');

  MzColumn column(String id) => MzColumn(
    id: id,
    title: id.toUpperCase(),
    width: const MzColumnWidth.fixed(_columnWidth),
    text: (i) => textOf(i, id),
    cellBuilder: !cfg.widgetCells || !_widgetColumns.contains(id)
        ? null
        : (context, cell) => id == 'c4'
              ? _StatefulCell(id, cell.row, textOf(cell.row, id))
              : _PlainCell(id, cell.row, textOf(cell.row, id)),
    editor: cfg.edit != _Edit.none && _editable.contains(id)
        ? textEditor
        : null,
    filterKind: cfg.filters ? MzFilterInputKind.text : MzFilterInputKind.none,
    aggregate: cfg.footer == _Footer.totals && id == 'c3'
        ? MzAggregate.sum
        : null,
    hidden: hidden.contains(id),
    minimized: minimized.contains(id),
    spanRows: cfg.merges && id == 'c1',
  );

  List<MzColumnNode> buildColumns() => [
    for (final id in order)
      if (!removed.contains(id)) column(id),
  ];

  List<MzColumnNode> get columns => cfg.columnsInField ? kept : buildColumns();

  /// Whether the row of record [r] is disabled (the app's own rule).
  bool disabled(_Rec r) => cfg.disables && r.id % 5 == 0;

  void fail(String code, String message) =>
      callbackViolation ??= _Violation(code, message);

  void onEdit(MzCellEditEvent event) {
    if (event is! MzCellEditEnd) return;
    final at = event.rowKey != null ? indexOfId(event.rowKey!) : event.row;
    final target = at >= 0 ? recAt(at) : null;
    final d = draft;
    if (event.cancelled) {
      draft = null;
      return;
    }
    if (d == null) {
      if (event.changed) {
        fail(
          'end-without-draft',
          'an edit end with a new value and no edit typed: $event',
        );
      }
    } else if (target?.id != d.id || event.columnId != d.column) {
      fail(
        'saved-into-other-record',
        'the user typed "${d.text}" into r${d.id}/${d.column}; the table '
            'reports $event, which is ${target ?? 'no record'}',
      );
    } else if (d.typed ? event.value != d.text : event.changed) {
      fail(
        'saved-wrong-value',
        'the user ${d.typed ? 'typed "${d.text}"' : 'typed nothing'} into '
            'r${d.id}/${d.column}; the table reports $event',
      );
    }
    draft = null;
    if (target == null || !event.changed) return;
    final value = '${event.value}';
    if (cfg.edit == _Edit.batch) {
      if (cfg.stagedInPlace) {
        pending.putIfAbsent(target.id, () => {})[event.columnId] = value;
      } else {
        pending = {
          ...pending,
          target.id: {...?pending[target.id], event.columnId: value},
        };
      }
    } else {
      target.values[event.columnId as String] = value;
      version++;
    }
  }

  /// The app applies a drop (rule 10): the dragged rows (or group) move
  /// to the drop place and into the group they land in. A move that does
  /// not name the dragged record is a violation.
  void onReorder(MzRowReorderEvent event) {
    if (event is! MzRowReorderEnd) return;
    final move = event.move;
    final held = dragged;
    dragged = null;
    if (move == null || event.cancelled) return;
    _reach(move.group == null ? 'row dropped' : 'group dropped');
    if (move.group case final group?) {
      final g = int.parse('${group.key}'.substring(1));
      final after = [
        for (final o in groupOrder)
          if (o != g && indexOfId('g$o') >= move.insertIndex) o,
      ];
      groupOrder
        ..remove(g)
        ..insert(
          after.isEmpty ? groupOrder.length : groupOrder.indexOf(after.first),
          g,
        );
      return;
    }
    final keys = move.keys.toList();
    if (held != null && !keys.contains(held)) {
      fail(
        'drag-other-record',
        'the user dragged r$held; the move names $keys',
      );
    }
    final moving = [
      for (final k in keys)
        if (indexOfId(k) case final i when i >= 0) ?recAt(i),
    ];
    final into = switch (move.toGroupKey) {
      final String key => int.parse(key.substring(1)),
      _ => null,
    };
    records.removeWhere(moving.contains);
    var at = records.length;
    if (move.after?.key case final int id) {
      final i = records.indexWhere((r) => r.id == id);
      if (i >= 0) at = i;
    } else if (move.before?.key case final int id) {
      final i = records.indexWhere((r) => r.id == id);
      if (i >= 0) at = i + 1;
    }
    for (final r in moving) {
      if (into != null) r.group = into;
    }
    records.insertAll(at, moving);
    version++;
  }
}

// ---------------------------------------------------------------------------
// Steps
// ---------------------------------------------------------------------------

enum _Op {
  sort,
  reverse,
  insertTop,
  insertMiddle,
  remove,
  replaceInPlace,
  swapList,
  editValue,
  stageFromCode,
  hide,
  show,
  reorder,
  minimize,
  removeColumn,
  restoreColumn,
  toggleKeys,
  startEdit,
  type,
  enter,
  endEdit,
  endEditCancel,
  escape,
  typeFilter,
  setFilterFromCode,
  takeFilter,
  ctrlA,
  tapCheckbox,
  scrollV,
  scrollX,
  scrollCacheIn,
  parentRebuild,
  toggleGroup,
  foldFromCode,
  dragRow,
  toggleBranch,
  toggleDetails,
  detailsFromCode,
  changeLabel,
  renameGroup,
  keyNav,
  paste,
  headerSort,
}

const Set<_Op> _columnOps = {
  _Op.hide,
  _Op.show,
  _Op.reorder,
  _Op.minimize,
  _Op.removeColumn,
  _Op.restoreColumn,
};

class _Step {
  const _Step(this.op, this.a, this.b, this.n);
  final _Op op;

  /// Where (a fraction of the rows, the columns or the scroll extent).
  final double a;

  /// How: below a half, a column change is an in-place edit of the kept
  /// list (with columns in a field); the other scroll axis' fraction.
  final double b;

  /// A unique number for typed text.
  final int n;

  bool get inPlace => b < 0.5;

  @override
  String toString() => '#$n ${op.name}(${a.toStringAsFixed(2)}${_how()})';

  String _how() => !_columnOps.contains(op)
      ? ''
      : inPlace
      ? ', in place'
      : ', new list';
}

/// A profile: which app and steps the seeds make, and which checks run.
class _Profile {
  const _Profile(
    this.name, {
    this.seeds = 30,
    this.staleBuilder = false,
    this.stagedInPlace = false,
    this.cancel = false,
    this.columnLeavesOwnDraft = false,
    this.appFilterDrafts = false,
    this.selectAllDisabled = false,
    this.newDelegateEachBuild = false,
    this.filterRowRebuild = false,
    this.keptEditRowRebuild = false,
    this.clickAwayFromHiddenEdit = false,
    this.shape = _Shape.flat,
    this.details = false,
    this.widgetCells = false,
    this.groupDrags = false,
    this.appBuilders = false,
    this.widgetsVersioned = false,
    this.groupSelection = false,
    this.merges,
    this.pasteDuringRebuild = false,
    this.screenReader = true,
    this.first = 0,
  });

  final String name;

  final int seeds;

  /// The first seed (a profile that pins one failing seed).
  final int first;

  /// H-1 (A8C-1): a builder with no dataVersion (columns in a field or
  /// written in build).
  final bool staleBuilder;

  /// A8C-6: the app stages values in one map, changed in place.
  final bool stagedInPlace;

  /// A8C-4: `endEdit(cancel: true)`.
  final bool cancel;

  /// A8C-2 and L8-3: with the table's own controller, the open edit's
  /// column hidden by an in-place edit of the list, or minimized.
  final bool columnLeavesOwnDraft;

  /// H-2: the app takes filter controllers and removes their columns.
  final bool appFilterDrafts;

  /// Item 11: select all leaves out the rows the app disables.
  final bool selectAllDisabled;

  /// New (gx4 N1): a parent rebuild of `MzTable` over a new delegate each
  /// build (whose `shouldRebuild` said its rows changed, before contract
  /// A5) lays out and paints its rows.
  final bool newDelegateEachBuild;

  /// New (gx4 N2): a parent rebuild of a table with a filter row lays out
  /// and paints the filter row and every box in it.
  final bool filterRowRebuild;

  /// New (gx4 N3): a parent rebuild lays out the row of the open edit
  /// that the app's change moved out of the view (kept mounted).
  final bool keptEditRowRebuild;

  /// New (gx4 N4): a click on another cell while the open edit's editor is
  /// not on screen (its row moved away, its column minimized) leaves the
  /// cursor inactive and keeps the draft.
  final bool clickAwayFromHiddenEdit;

  /// hx3: grouped rows or a tree, folded by the user and the app.
  final _Shape shape;

  /// hx3: row details, opened by the user and the app.
  final bool details;

  /// hx3: widget cells (stateful and stateless), scrolled sideways.
  final bool widgetCells;

  /// hx3: a mouse drags rows and group rows (grouped rows).
  final bool groupDrags;

  /// H9-5: header, footer and detail builders read app state that
  /// changes with no other news; footer totals change in place.
  final bool appBuilders;

  /// H9-2: widget cells, and a builder whose dataVersion moves with every
  /// change (the docs' advice).
  final bool widgetsVersioned;

  /// H9-3: grouped rows with selection, groups renamed and ticked, over a
  /// delegate whose rows change with the same count and no version.
  final bool groupSelection;

  /// H10-1: merged cells (c1 spans rows) over kept columns, the builder
  /// holding its dataVersion (true) or passing none (false); value edits
  /// split runs and join a record to its neighbour's run.
  final bool? merges;

  /// M10-1: the parent rebuilds (and, with keys, the app reorders its
  /// rows) while the clipboard answers a Ctrl+V: the paste reaches the
  /// record pasted into, never another, and is never lost.
  final bool pasteDuringRebuild;

  /// Whether a screen reader is on (the test binding's default). Without
  /// one, a row in the cache area only reads and builds new data as it
  /// scrolls on (H9-6 for data, jx5): such a profile scrolls rows held in
  /// the cache area on ([_Op.scrollCacheIn]), and the check finds each one
  /// showing the app's data.
  final bool screenReader;

  List<_Op> ops(_Config cfg) => [
    for (final op in _Op.values)
      if (_allows(op, cfg))
        for (var w = 0; w < _weight(op); w++) op,
  ];

  bool _allows(_Op op, _Config cfg) => switch (op) {
    _Op.toggleKeys => cfg.keysToggle,
    _Op.startEdit ||
    _Op.type ||
    _Op.enter ||
    _Op.escape => cfg.edit != _Edit.none,
    _Op.endEdit => cfg.edit != _Edit.none && cfg.appController,
    _Op.endEditCancel => cfg.edit != _Edit.none && cfg.appController,
    _Op.typeFilter => cfg.filters,
    _Op.setFilterFromCode || _Op.takeFilter => cfg.filters && cfg.appController,
    _Op.tapCheckbox => cfg.selection,
    _Op.keyNav => cfg.edit != _Edit.none,
    _Op.paste => cfg.clipboard,
    _Op.headerSort => cfg.sorting,
    _Op.renameGroup => cfg.grouped,
    _Op.stageFromCode => cfg.edit == _Edit.batch,
    _Op.toggleGroup || _Op.foldFromCode => cfg.grouped,
    _Op.dragRow => cfg.drags,
    _Op.toggleBranch => cfg.tree,
    _Op.toggleDetails || _Op.detailsFromCode => cfg.details,
    _Op.scrollCacheIn => !screenReader,
    _ => true,
  };

  int _weight(_Op op) => switch (op) {
    _Op.startEdit => 4,
    _Op.type => 3,
    _Op.enter || _Op.endEdit => 2,
    _Op.endEditCancel => cancel ? 3 : 1,
    _Op.keyNav => 3,
    _Op.changeLabel => appBuilders ? 4 : 1,
    _Op.renameGroup || _Op.tapCheckbox when groupSelection => 4,
    _Op.hide || _Op.show => columnLeavesOwnDraft ? 3 : 1,
    _Op.minimize => columnLeavesOwnDraft ? 3 : 1,
    _Op.removeColumn => appFilterDrafts ? 3 : 1,
    _Op.takeFilter || _Op.typeFilter => appFilterDrafts ? 3 : 1,
    _Op.ctrlA => selectAllDisabled ? 3 : 1,
    _Op.tapCheckbox => clickAwayFromHiddenEdit ? 3 : 1,
    _Op.sort ||
    _Op.swapList ||
    _Op.replaceInPlace ||
    _Op.editValue => staleBuilder || widgetsVersioned || merges != null ? 3 : 2,
    _Op.paste when pasteDuringRebuild => 5,
    _Op.parentRebuild => 2,
    _Op.stageFromCode => stagedInPlace ? 3 : 1,
    _Op.toggleGroup || _Op.toggleBranch || _Op.toggleDetails => 3,
    _Op.dragRow => 4,
    _Op.scrollX => widgetCells ? 5 : 1,
    _Op.scrollCacheIn => 4,
    _ => 1,
  };

  @override
  String toString() => name;
}

/// The violation of an app widget cell built off screen (in a cache
/// row) for another row than the one that holds it, or with a value the
/// app no longer has.
_Violation? _staleOffscreenCell(Element e, _App a) {
  final (column, index, text) = switch (e.widget) {
    _StatefulCell(:final column, :final row, :final text) => (
      column,
      row,
      text,
    ),
    _PlainCell(:final column, :final row, :final text) => (column, row, text),
    _ => (null, null, null),
  };
  if (column == null || !a.shown(column) || a.minimized.contains(column)) {
    return null;
  }
  RawMzTableRow? host;
  e.visitAncestorElements((p) {
    if (p.widget case final RawMzTableRow r) host = r;
    return host == null;
  });
  final row = host;
  if (row == null || row.role != MzTableRowRole.data) return null;
  _reach('off-screen widget cell checked');
  final expected = a.textOf(row.index, column);
  if (index == row.index && text == expected) return null;
  return _Violation(
    'cache-widget-cell-stale',
    'off screen, row ${row.index} column $column holds a cell built for '
        'row $index with "$text"; the app has "$expected"',
  );
}

const _profiles = [
  _Profile('contract', seeds: 100),
  _Profile(
    'H9-2 widget cells, a dataVersion that moves with each change',
    widgetsVersioned: true,
  ),
  _Profile(
    'H9-3 group rows renamed and ticked, same count, no version',
    seeds: 20,
    shape: _Shape.grouped,
    groupSelection: true,
  ),
  _Profile(
    'H9-4 banner rows move with their records',
    seeds: 20,
    shape: _Shape.banners,
  ),
  _Profile(
    'H9-5 header, footer and detail builders read app state',
    appBuilders: true,
  ),
  _Profile('H-1 builder without dataVersion', staleBuilder: true),
  _Profile('A8C-6 values staged in place', stagedInPlace: true),
  _Profile('A8C-4 endEdit(cancel: true)', cancel: true),
  _Profile(
    "A8C-2 / L8-3 own controller, edit's column hidden in place or minimized",
    columnLeavesOwnDraft: true,
  ),
  _Profile(
    "H-2 app's filter controllers when their column goes",
    appFilterDrafts: true,
  ),
  _Profile(
    'item 11 select all leaves disabled rows out',
    selectAllDisabled: true,
  ),
  _Profile(
    'N1 parent rebuild over a new delegate made each build',
    newDelegateEachBuild: true,
  ),
  _Profile('N2 parent rebuild with a filter row', filterRowRebuild: true),
  _Profile(
    "N3 parent rebuild with the open edit's row moved out of view",
    seeds: 80,
    keptEditRowRebuild: true,
  ),
  _Profile(
    'N4 a click away from an edit whose editor is not on screen',
    clickAwayFromHiddenEdit: true,
  ),
  _Profile('hx3 grouped rows, folded', seeds: 15, shape: _Shape.grouped),
  _Profile(
    'hx3 grouped rows, rows and groups dragged',
    seeds: 15,
    shape: _Shape.grouped,
    groupDrags: true,
  ),
  _Profile('hx3 tree, branches folded', seeds: 15, shape: _Shape.tree),
  _Profile('hx3 widget cells scrolled sideways', seeds: 15, widgetCells: true),
  _Profile('hx3 row details', seeds: 15, details: true),
  _Profile(
    'H10-1 merged cells over kept columns, a held dataVersion',
    seeds: 20,
    merges: true,
  ),
  _Profile(
    'H10-1 merged cells over kept columns, no dataVersion',
    seeds: 20,
    merges: false,
  ),
  _Profile(
    'M10-1 a paste while the parent rebuilds',
    seeds: 20,
    pasteDuringRebuild: true,
  ),
  _Profile(
    'jx5 no screen reader: cache rows read new data as they scroll on',
    seeds: 40,
    screenReader: false,
  ),
  _Profile(
    'jx5 no screen reader: widget cells, cache rows scroll on',
    seeds: 15,
    widgetCells: true,
    screenReader: false,
  ),
  _Profile(
    'jx5 no screen reader: grouped rows, cache rows scroll on',
    seeds: 15,
    shape: _Shape.grouped,
    screenReader: false,
  ),
  _Profile(
    "hx3-F1 tree: the open edit's record moves off screen; its kept row "
    'builds at its new place, no two rows carry one index (pinned seed 33)',
    seeds: 1,
    first: 33,
    shape: _Shape.tree,
  ),
];

List<_Step> _stepsOf(Random random, _Profile p, _Config cfg, int count) {
  final ops = p.ops(cfg);
  return [
    for (var i = 0; i < count; i++)
      _Step(
        ops[random.nextInt(ops.length)],
        random.nextDouble(),
        random.nextDouble(),
        i,
      ),
  ];
}

// ---------------------------------------------------------------------------
// The run
// ---------------------------------------------------------------------------

/// What the screen holds, read in one walk of the tree: the data rows,
/// the open cell editor's text field and each filter box's.
class _Screen {
  _Screen(WidgetTester tester) {
    // Onstage only, as a finder walks (a row kept alive outside the cache
    // area is not painted); every data row's index is read, kept ones too.
    void visit(Element e, {bool editorAbove = false, Object? boxAbove}) {
      final w = e.widget;
      var inEditor = editorAbove;
      var inBox = boxAbove;
      if (w is RawMzTableRow && w.role == MzTableRowRole.data) {
        indexes.add(w.index);
      }
      if (w is RawMzTableRow) {
        if (e.renderObject case final RenderMzTableRow row
            when row.attached && row.role == MzTableRowRole.data) {
          all.add(row);
        } else if (e.renderObject case final RenderMzTableRow row
            when row.attached && row.role == MzTableRowRole.group) {
          groups.add((row, w.label));
        }
      } else if (w is _StatefulCell || w is _PlainCell || w is _Detail) {
        built.add(e);
      } else if (w is _AppCell || w is _BannerRow) {
        built.add(e);
      } else if (w.key == _viewKey) {
        final box = e.renderObject! as RenderBox;
        view = box.localToGlobal(Offset.zero) & box.size;
      } else if (w is MzCellTextEditor) {
        editor = e;
        inEditor = true;
      } else if (w is MzTypedFilterBox) {
        inBox = w.field.column.id;
      } else if (w is EditableText) {
        if (inEditor) editorField ??= w;
        if (inBox != null) boxes[inBox] = w;
      }
      final onstage = <Element>{};
      e
        ..debugVisitOnstageChildren(onstage.add)
        ..visitChildren((c) {
          if (onstage.contains(c)) {
            visit(c, editorAbove: inEditor, boxAbove: inBox);
          } else {
            kept(c);
          }
        });
    }

    kept = (e) {
      if (e.widget case RawMzTableRow(
        role: MzTableRowRole.data,
        :final index,
      )) {
        indexes.add(index);
      }
      e.visitChildren(kept);
    };
    visit(tester.binding.rootElement!);
    // The rows the table shows. A row kept mounted out of its place (the
    // open editor's, after its record moved away) is not shown: the
    // view's clip hides it. The rows in the cache area are checked as they
    // scroll in.
    rows = [
      for (final row in all)
        if ((row.localToGlobal(Offset.zero) & row.size).overlaps(view)) row,
    ];
  }

  /// Whether a row is mounted past the view and its cache area (the
  /// focused editor's row, kept after its record moved away).
  bool get keepsRowAway {
    final area = view.inflate(_cacheExtent + _rowHeight);
    return all.any(
      (row) => !(row.localToGlobal(Offset.zero) & row.size).overlaps(area),
    );
  }

  final all = <RenderMzTableRow>[];
  late final List<RenderMzTableRow> rows;

  /// The index of every mounted data row, kept-alive ones too.
  final indexes = <int>[];
  late void Function(Element e) kept;

  /// The group rows (with their labels), and the widget cells and detail
  /// areas the app's builders made.
  final groups = <(RenderMzTableRow, String?)>[];
  final built = <Element>[];

  /// The global rect of [e]'s box, when it shows in the view.
  Rect? shownRect(Element e) => switch (e.renderObject) {
    final RenderBox box when box.attached && box.hasSize =>
      switch (box.localToGlobal(Offset.zero) & box.size) {
        final r when r.overlaps(view.deflate(1)) => r,
        _ => null,
      },
    _ => null,
  };

  /// The data row whose box holds [y], or null.
  RenderMzTableRow? rowAt(double y) {
    for (final row in rows) {
      final r = row.localToGlobal(Offset.zero) & row.size;
      if (r.top <= y && y < r.bottom) return row;
    }
    return null;
  }

  Rect view = Rect.zero;
  Element? editor;
  EditableText? editorField;
  final boxes = <Object, EditableText>{};

  Rect? get editorRect => switch (editor?.renderObject) {
    final RenderBox box when box.hasSize =>
      box.localToGlobal(Offset.zero) & box.size,
    _ => null,
  };
}

/// One app over one table, run step by step.
class _Run {
  _Run(this.tester, this.cfg, this.profile) : app = _App(cfg);

  final WidgetTester tester;
  final _Config cfg;
  final _Profile profile;
  final _App app;
  final controller = MzTableController();
  final node = FocusNode(debugLabel: 'table');
  final vScroll = ScrollController();
  final hScroll = ScrollController();
  late final _NotifyingRows notifying = _NotifyingRows(app);
  late StateSetter _setState;
  final done = <String>[];

  /// The clipboard's text (Ctrl+V reads it), answered once [clipGate]
  /// completes.
  String clip = '';
  Completer<void>? clipGate;

  /// The column that left the table with the open edit in it, with the
  /// table's own controller (its draft must go).
  String? _leftColumn;

  void rebuild([VoidCallback? fn]) => _setState(fn ?? () {});

  /// The app's rows changed: it tells the table as its delegate wants.
  void dataChanged(VoidCallback fn) {
    fn();
    app.version++;
    app.relayout();
    if (cfg.rows == _Rows.listenable) {
      notifying.changed();
    } else {
      rebuild();
    }
  }

  Widget table() {
    final a = app;
    final keyed = a.keyed;
    final delegateTable = cfg.rows != _Rows.builder;
    final editing = cfg.edit == _Edit.none
        ? null
        : MzTableEditing(
            mode: cfg.edit == _Edit.batch ? MzEditMode.batch : MzEditMode.cell,
            onEdit: (e) {
              a.onEdit(e);
              if (e is MzCellEditEnd) rebuild();
            },
            pending: a.pending,
          );
    final selection = !cfg.selection
        ? null
        : MzTableSelection.rows(
            selected: a.selected,
            onChanged: (change) =>
                rebuild(() => a.selected = change.applyTo(a.selected)),
            checkboxColumn: const MzCheckboxColumn(),
          );
    final filtering = !cfg.filters
        ? null
        : MzTableFiltering(
            inputs: a.inputs,
            onChanged: (change) => rebuild(() {
              a.inputs = change.applyTo(a.inputs);
            }),
          );
    final style = !cfg.disables
        ? null
        : MzTableStyle(
            row: (i) => switch (a.recAt(i)) {
              final r? when a.disabled(r) => const MzRowStyle(enabled: false),
              _ => null,
            },
          );
    // Folds and drops: the app applies them and tells the table as its
    // delegate wants.
    final grouping = !cfg.grouped
        ? null
        : MzTableGrouping(
            onExpansionChanged: (change) => dataChanged(() {
              _reach('group folded by the user');
              final g = int.parse('${change.key}'.substring(1));
              change.expanded ? a.collapsed.remove(g) : a.collapsed.add(g);
            }),
          );
    final tree = !cfg.tree
        ? null
        : MzTableTree(
            column: 'c0',
            onExpansionChanged: (change) => dataChanged(() {
              _reach('branch folded by the user');
              final id = change.key as int;
              change.expanded
                  ? a.expandedRoots.add(id)
                  : a.expandedRoots.remove(id);
            }),
          );
    final details = !cfg.details
        ? null
        : MzRowDetails(
            expanded: a.detailsOpen,
            toggleColumn: 'c0',
            onExpansionChanged: (change) => rebuild(() {
              _reach('details by the user');
              a.detailsOpen = {...a.detailsOpen}..remove(change.key);
              if (change.expanded) a.detailsOpen.add(change.key);
            }),
            builder: a.detail,
          );
    final reordering = !cfg.drags
        ? null
        : MzRowReordering(
            onReorder: (event) {
              if (event is! MzRowReorderEnd) return;
              dataChanged(() => a.onReorder(event));
            },
          );
    final header = cfg.header
        ? MzTableHeader(cellBuilder: a.headerCell)
        : const MzTableHeader();
    final footer = switch (cfg.footer) {
      _Footer.none => null,
      _Footer.cells => MzTableFooter(cellBuilder: a.footerCell),
      _Footer.totals => MzTableFooter.totals(totals: a.totals),
    };
    final sorting = !cfg.sorting
        ? null
        : MzTableSorting(
            sortKeys: a.sortKeys,
            multiSort: false,
            onSort: (change) {
              final tapped = _sortTapped;
              _sortTapped = null;
              if (tapped != change.columnId) {
                a.fail(
                  'sort-other-column',
                  'a tap on the header of $tapped sorts ${change.columnId}',
                );
              }
              dataChanged(() {
                a.sortKeys = change.keys;
                final key = change.keys.firstOrNull;
                if (key == null) return;
                final id = '${key.columnId}';
                final values = {
                  for (final rec in a.records) rec: a.valueOf(rec, id),
                };
                final sign = key.order == MzSortOrder.descending ? -1 : 1;
                a.records = [...a.records]
                  ..sort((x, y) => sign * values[x]!.compareTo(values[y]!));
              });
            },
          );
    final clipboard = !cfg.clipboard
        ? null
        : MzTableClipboard(
            onPaste: (paste) {
              final into = a.pasteInto;
              a.pasteInto = null;
              final at = paste.rowKey != null
                  ? a.indexOfId(paste.rowKey!)
                  : paste.row;
              final rec = at >= 0 ? a.recAt(at) : null;
              if (into == null ||
                  rec?.id != into.$1 ||
                  paste.column != into.$2) {
                a.fail(
                  'pasted-into-other-cell',
                  'the user pasted into '
                      '${into == null ? 'no cell' : 'r${into.$1}/${into.$2}'}; '
                      'the table reports row ${paste.row} (key '
                      '${paste.rowKey}, ${rec ?? 'no record'}) column '
                      '${paste.column}',
                );
              }
              if (rec == null || paste.values.isEmpty) return;
              dataChanged(
                () => rec.values['${paste.column}'] = paste.values[0][0]!,
              );
            },
          );
    final vertical = ScrollableDetails.vertical(controller: vScroll);
    final horizontal = ScrollableDetails.horizontal(controller: hScroll);
    final ctrl = cfg.appController ? controller : null;
    final rowsOf = switch (cfg.rows) {
      _Rows.listenable => notifying,
      _Rows.delegate => _NewRows(a),
      _Rows.builder => MzTableBuilderDelegate(
        rowCount: a.entries.length,
        rowKey: keyed ? (i) => a.recAt(i)!.id : null,
        indexOfRowKey: keyed ? a.indexOfId : null,
        dataVersion: cfg.versioned ? a.version : null,
      ),
    };
    if (cfg.sliver) {
      return CustomScrollView(
        key: _viewKey,
        controller: vScroll,
        scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(
          _cacheExtent,
        ),
        slivers: [
          MzSliverTable(
            delegate: rowsOf,
            columns: a.columns,
            itemExtent: _rowHeight,
            horizontalDetails: horizontal,
            controller: ctrl,
            focusNode: node,
            editing: editing,
            selection: selection,
            filtering: filtering,
            sorting: sorting,
            clipboard: clipboard,
            header: header,
            footer: footer,
            style: style,
            grouping: grouping,
            tree: tree,
            rowDetails: details,
            rowReordering: reordering,
          ),
        ],
      );
    }
    if (!delegateTable) {
      return MzTable.builder(
        rowCount: a.entries.length,
        rowKey: keyed ? (i) => a.recAt(i)!.id : null,
        indexOfRowKey: keyed ? a.indexOfId : null,
        dataVersion: cfg.versioned ? a.version : null,
        columns: a.columns,
        itemExtent: _rowHeight,
        cacheExtent: _cacheExtent,
        verticalDetails: vertical,
        horizontalDetails: horizontal,
        controller: ctrl,
        focusNode: node,
        editing: editing,
        selection: selection,
        filtering: filtering,
        sorting: sorting,
        clipboard: clipboard,
        header: header,
        footer: footer,
        style: style,
        rowDetails: details,
        key: _viewKey,
      );
    }
    return MzTable(
      key: _viewKey,
      delegate: rowsOf,
      columns: a.columns,
      itemExtent: _rowHeight,
      cacheExtent: _cacheExtent,
      verticalDetails: vertical,
      horizontalDetails: horizontal,
      controller: ctrl,
      focusNode: node,
      editing: editing,
      selection: selection,
      filtering: filtering,
      sorting: sorting,
      clipboard: clipboard,
      header: header,
      footer: footer,
      style: style,
      grouping: grouping,
      tree: tree,
      rowDetails: details,
      rowReordering: reordering,
    );
  }

  /// The column whose header the user tapped to sort.
  Object? _sortTapped;

  Future<void> mount() async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method != 'Clipboard.getData') return null;
        await clipGate?.future;
        return <String, Object?>{'text': clip};
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox.fromSize(
              size: _tableSize,
              child: MzTableTheme.merge(
                data: const MzTableThemeData(
                  dataRowHeight: _rowHeight,
                  groupTheme: MzTableRowThemeData(height: _rowHeight),
                ),
                child: StatefulBuilder(
                  builder: (context, setState) {
                    _setState = setState;
                    return table();
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // A rebuild before the steps, so they start with rows held in the
    // cache area as they did before.
    rebuild();
    await tester.pump();
  }

  Future<void> unmount() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    );
    controller.dispose();
    node.dispose();
    vScroll.dispose();
    hScroll.dispose();
    notifying.dispose();
  }

  // --- reading the screen -------------------------------------------------

  /// The table's controller: the app's, or the table's own.
  MzTableController get tableController {
    if (cfg.appController) return controller;
    final state = tester.state(
      // Also where it is scrolled out of the view.
      find.byType(MzSliverTable, skipOffstage: false),
    );
    return (state as dynamic).controller as MzTableController;
  }

  List<RenderMzTableRow> get dataRows => [
    for (final element in find.byType(RawMzTableRow).evaluate())
      if (element.renderObject case final RenderMzTableRow row
          when row.attached && row.role == MzTableRowRole.data)
        row,
  ];

  Rect get tableRect => tester.getRect(find.byKey(_viewKey));

  /// The top of the rows' view (under the header and the filter row).
  double get bodyTop {
    var top = tester.getRect(headerRow()).bottom;
    final filters = find.byType(MzFilterRow);
    if (filters.evaluate().isNotEmpty) {
      top = max(top, tester.getRect(filters.first).bottom);
    }
    return top;
  }

  /// The bottom of the rows' view (above the scrollbar and the footer).
  double get bodyBottom => [
    tableRect.bottom - 14,
    for (final e in find.byType(RawMzTableRow).evaluate())
      if (e.renderObject case final RenderMzTableRow row
          when row.attached && row.role == MzTableRowRole.footer)
        rowRect(row).top,
  ].reduce(min);

  Rect rowRect(RenderMzTableRow row) =>
      row.localToGlobal(Offset.zero) & row.size;

  /// Where the cell of row [row] in column [id] can be tapped, or null.
  Offset? tapTarget(RenderMzTableRow row, String id) {
    final local = row.debugCellRects[id];
    if (local == null) return null;
    final rect = local.shift(row.localToGlobal(Offset.zero));
    final view = tableRect;
    final left = view.left + (cfg.selection && id != 'select' ? 40 : 0);
    if (rect.top < bodyTop ||
        rect.bottom > bodyBottom ||
        rect.left < left ||
        rect.right > view.right - 14 ||
        rect.width < 20) {
      return null;
    }
    // A group row stuck at the top covers the rows under it.
    for (final (group, _) in _Screen(tester).groups) {
      if (rowRect(group).inflate(1).overlaps(rect)) return null;
    }
    return rect.center;
  }

  /// Data rows wholly in the view, top to bottom.
  List<RenderMzTableRow> get rowsInView {
    final top = bodyTop;
    final bottom = bodyBottom;
    final rows = [
      for (final row in dataRows)
        if (rowRect(row) case final r when r.top >= top && r.bottom <= bottom)
          row,
    ]..sort((a, b) => rowRect(a).top.compareTo(rowRect(b).top));
    return rows;
  }

  Finder get editor => find.byType(MzCellTextEditor);

  Finder get editorText =>
      find.descendant(of: editor, matching: find.byType(EditableText));

  bool get editorOpen => editorText.evaluate().isNotEmpty;

  Finder filterBox(String id) => find.byWidgetPredicate(
    (w) => w is MzTypedFilterBox && w.field.column.id == id,
  );

  // --- steps --------------------------------------------------------------

  Future<void> apply(_Step s) async {
    final a = app;
    final r = a.records;
    int at(int length) => min((s.a * length).floor(), length - 1);
    switch (s.op) {
      case _Op.sort:
        // The app's sort: a new sorted list, by a column's text.
        final id = _colIds[at(_colIds.length)];
        dataChanged(() {
          final keys = {for (final rec in r) rec: a.valueOf(rec, id)};
          a.records = [...r]..sort((x, y) => keys[x]!.compareTo(keys[y]!));
        });
      case _Op.reverse:
        // In place.
        dataChanged(() {
          for (var i = 0, j = r.length - 1; i < j; i++, j--) {
            final t = r[i];
            r[i] = r[j];
            r[j] = t;
          }
        });
      case _Op.insertTop:
        dataChanged(() => r.insert(0, _Rec(a.nextId++)));
      case _Op.insertMiddle:
        dataChanged(() => r.insert(r.length ~/ 2, _Rec(a.nextId++)));
      case _Op.remove when r.length > 1:
        dataChanged(() => r.removeAt(at(r.length)));
      case _Op.replaceInPlace when r.isNotEmpty:
        dataChanged(() => r[at(r.length)] = _Rec(a.nextId++));
      case _Op.swapList when r.isNotEmpty:
        // Another list of as many records: some new, the rest shuffled.
        dataChanged(() {
          final random = Random(s.n);
          a.records = [
            for (final rec in [...r]..shuffle(random))
              if (random.nextInt(3) == 0) _Rec(a.nextId++) else rec,
          ];
        });
      case _Op.stageFromCode when r.isNotEmpty:
        // The app stages a value itself (a fill, a paste it applies).
        final rec = r[at(r.length)];
        final id = _colIds[(s.b * _colIds.length).floor() % _colIds.length];
        rebuild(() {
          if (cfg.stagedInPlace) {
            a.pending.putIfAbsent(rec.id, () => {})[id] = 'p${s.n}';
          } else {
            a.pending = {
              ...a.pending,
              rec.id: {...?a.pending[rec.id], id: 'p${s.n}'},
            };
          }
        });
      case _Op.editValue when r.isNotEmpty:
        final i = at(r.length);
        final rec = r[i];
        if (cfg.merges && s.b < 0.6) {
          // A value of c1 a neighbour has (joins its run), or a new one
          // (splits its run). A value edit keeps the dataVersion (H10-1).
          final next = s.b < 0.4 && i > 0
              ? a.valueOf(r[i - 1], 'c1')
              : s.b < 0.5 && i + 1 < r.length
              ? a.valueOf(r[i + 1], 'c1')
              : 'v${s.n}';
          rebuild(() => rec.values['c1'] = next);
        } else {
          final id = _colIds[(s.b * _colIds.length).floor() % _colIds.length];
          dataChanged(() => rec.values[id] = 'v${s.n}');
        }
      case _Op.hide:
        final id = _shownColumn(s);
        if (id != null) _column(s, id, () => a.hidden.add(id));
      case _Op.show:
        final hidden = [...a.hidden];
        if (hidden.isNotEmpty) {
          final id = hidden[at(hidden.length)];
          _column(s, id, () => a.hidden.remove(id));
        }
      case _Op.minimize:
        final id = _shownColumn(s);
        if (id != null) {
          _column(s, id, () {
            if (!a.minimized.remove(id)) a.minimized.add(id);
          });
        }
      case _Op.reorder:
        final id = _shownColumn(s);
        if (id != null) _column(s, id, () {}, move: true);
      case _Op.removeColumn:
        final id = _shownColumn(s);
        if (id != null) _column(s, id, () => a.removed.add(id));
      case _Op.restoreColumn:
        final gone = [...a.removed];
        if (gone.isNotEmpty) {
          final id = gone[at(gone.length)];
          _column(s, id, () => a.removed.remove(id));
        }
      case _Op.toggleKeys:
        dataChanged(() => a.keyed = !a.keyed);
      case _Op.startEdit:
        await _startEdit(s);
      case _Op.type when editorOpen && a.draft != null:
        final text = 't${s.n}';
        await tester.enterText(editorText, text);
        a.draft!
          ..text = text
          ..typed = true;
      case _Op.enter when editorOpen:
        await tester.showKeyboard(editorText);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
      // Ending an edit whose editor is not on screen: the A8C-4 profile.
      case _Op.endEdit when editorOpen || profile.cancel:
        controller.endEdit();
      case _Op.endEditCancel:
        controller.endEdit(cancel: true);
        // Nothing is reported: the app's own call.
        a.draft = null;
      case _Op.escape when editorOpen:
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
      case _Op.typeFilter:
        final id = _filterable(s);
        if (id != null) {
          final text = 'f${s.n}';
          await tester.enterText(
            find.descendant(
              of: filterBox(id),
              matching: find.byType(EditableText),
            ),
            text,
          );
          a.filterText[id] = text;
          // The box reports after its pause.
          await tester.pump(kMzFilterTypingDelay * 2);
        }
      case _Op.takeFilter:
        final id = _filterable(s, any: true);
        if (id != null && !a.heldFilters.containsKey(id)) {
          a.heldFilters[id] = controller.filterDraft(id);
        }
      case _Op.setFilterFromCode:
        final held = [...a.heldFilters.keys];
        if (held.isNotEmpty) {
          final id = held[at(held.length)];
          final text = 'code${s.n}';
          // The app's filter set from code: its box text and its input.
          a.heldFilters[id]!.text = text;
          a.filterText[id] = text;
          rebuild(() {
            a.inputs = {
              ...a.inputs,
              id: MzColumnFilterInput(columnId: id, text: text),
            };
          });
        }
      case _Op.ctrlA when !editorOpen:
        node.requestFocus();
        await tester.pump();
        final before = a.selected;
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        if (profile.selectAllDisabled && !identical(before, a.selected)) {
          final wrong = [
            for (final rec in a.records)
              if (a.disabled(rec) && a.selected.contains(rec.id)) rec,
          ];
          if (wrong.isNotEmpty) {
            a.fail(
              'select-all-disabled',
              "after Ctrl+A the app's selection holds the disabled rows "
                  '$wrong',
            );
          }
        }
      // A click elsewhere while the open edit's editor is not on screen:
      // the N4 profile.
      case _Op.tapCheckbox
          when profile.clickAwayFromHiddenEdit ||
              editorOpen ||
              tableController.draft.cell == null:
        final rows = rowsInView;
        if (rows.isNotEmpty) {
          final row = rows[at(rows.length)];
          final target = tapTarget(row, 'select');
          if (a.recAt(row.index) case final rec? when target != null) {
            final before = a.selected;
            await tester.tapAt(target);
            await tester.pump(const Duration(milliseconds: 400));
            final wrong = [
              for (final other in a.records)
                if (other != rec &&
                    a.selected.contains(other.id) &&
                    !before.contains(other.id))
                  other,
            ];
            if (wrong.isNotEmpty) {
              a.fail(
                'selected-other-record',
                'a tap on the checkbox of $rec (row ${row.index}) selected '
                    '$wrong',
              );
            }
          }
        }
      case _Op.scrollV when vScroll.hasClients:
        vScroll.jumpTo(s.a * vScroll.position.maxScrollExtent);
      case _Op.scrollX when hScroll.hasClients:
        hScroll.jumpTo(s.a * hScroll.position.maxScrollExtent);
      case _Op.scrollCacheIn when vScroll.hasClients:
        // A row held in the cache area only (off screen, past the view's
        // ends) scrolls on by the least amount: the check after the step
        // finds it showing the app's data (H9-6 for data).
        final view = tableRect;
        final area = view.inflate(_cacheExtent + _rowHeight);
        final held = [
          for (final row in dataRows)
            if (rowRect(row) case final r
                when !r.overlaps(view) && r.overlaps(area))
              r,
        ];
        if (held.isEmpty) return;
        final r = held[at(held.length)];
        final by = r.top >= view.bottom
            ? r.bottom - view.bottom + 14
            : r.top - bodyTop;
        final p = vScroll.position;
        vScroll.jumpTo(
          (p.pixels + by).clamp(p.minScrollExtent, p.maxScrollExtent),
        );
        _reach('cache row scrolled on');
      // A parent rebuild with nothing changed (P7-2). Columns written in
      // build are new column objects, which the README says the table
      // reads again: only kept columns count.
      case _Op.parentRebuild
          when cfg.columnsInField &&
              (cfg.rows != _Rows.delegate || profile.newDelegateEachBuild):
        await _parentRebuild();
        return;
      case _Op.parentRebuild:
        rebuild();
      case _Op.toggleGroup:
        // The user folds or opens a group: a tap on its row.
        final groups = [
          for (final (row, _) in _Screen(tester).groups)
            if (rowRect(row) case final r
                when r.top >= bodyTop && r.bottom <= bodyBottom)
              r,
        ];
        if (groups.isEmpty) return;
        final r = groups[at(groups.length)];
        await tester.tapAt(Offset(r.left + 60, r.center.dy));
        await tester.pump(const Duration(milliseconds: 400));
      case _Op.foldFromCode:
        final g = a.groupOrder[at(a.groupOrder.length)];
        dataChanged(() {
          if (!a.collapsed.remove(g)) a.collapsed.add(g);
        });
      case _Op.toggleBranch || _Op.toggleDetails:
        // A tap on the marker in column c0 (a branch's at its depth).
        final rows = [
          for (final row in rowsInView)
            if (a.recAt(row.index) case final rec?
                when s.op == _Op.toggleDetails ||
                    (a.nodes[rec.id]?.hasChildren ?? false))
              row,
        ];
        if (rows.isEmpty) return;
        final row = rows[at(rows.length)];
        final target = tapTarget(row, 'c0');
        if (target == null || a.minimized.contains('c0')) return;
        final cell = rowRect(row);
        final left = row.debugCellRects['c0']!.left + cell.left;
        await tester.tapAt(Offset(left + 12, cell.center.dy));
        await tester.pump(const Duration(milliseconds: 400));
      case _Op.detailsFromCode when r.isNotEmpty:
        final id = r[at(r.length)].id;
        rebuild(
          () => a.detailsOpen = a.detailsOpen.contains(id)
              ? ({...a.detailsOpen}..remove(id))
              : {...a.detailsOpen, id},
        );
      case _Op.dragRow:
        await _dragRow(s);
      case _Op.changeLabel:
        // App state the header, footer and detail builders read, and the
        // footer totals changed in place: no other news (H9-5).
        rebuild(() {
          a.label++;
          a.totals['c3'] = a.label * 10;
        });
      case _Op.renameGroup:
        final g = a.groupOrder[at(a.groupOrder.length)];
        // The same key and count, no version (H9-3): only the label moves.
        rebuild(() => a.groupNames[g] = 'n${s.n}');
      case _Op.keyNav when editorOpen:
        // Arrows, Tab and Shift+Tab while an edit is open: the edit ends
        // (or the caret moves) and the cursor may go to another record.
        const keys = [
          LogicalKeyboardKey.arrowDown,
          LogicalKeyboardKey.arrowUp,
          LogicalKeyboardKey.tab,
          LogicalKeyboardKey.tab,
          LogicalKeyboardKey.arrowRight,
        ];
        final key = keys[at(keys.length)];
        final shift = s.b < 0.3;
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(key);
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
      case _Op.paste when !editorOpen:
        await _paste(s);
      case _Op.headerSort when !editorOpen:
        final shown = [
          for (final id in a.order)
            if (a.shown(id) && !a.minimized.contains(id)) id,
        ];
        // The header leaves the view with a table that is scrolled past.
        if (shown.isEmpty || headerRow().evaluate().isEmpty) return;
        final id = shown[at(shown.length)];
        final header = tester.renderObject<RenderMzTableRow>(headerRow());
        final local = header.debugCellRects[id];
        if (local == null) return;
        final rect = local.shift(header.localToGlobal(Offset.zero));
        final view = tableRect;
        if (rect.left < view.left + (cfg.selection ? 40 : 0) ||
            rect.right > view.right - 14 ||
            rect.width < 30) {
          return;
        }
        _sortTapped = id;
        await tester.tapAt(rect.centerLeft + const Offset(12, 0));
        await tester.pump(const Duration(milliseconds: 400));
        _sortTapped = null;
      // A step that does not apply now (no editor, no rows, ...).
      case _:
        return;
    }
    await tester.pump();
  }

  /// A mouse drags a row (or a group row) and drops it on another row's
  /// place, as on a desktop, where a plain drag picks a row up.
  Future<void> _dragRow(_Step s) async {
    final screen = _Screen(tester);
    final top = bodyTop;
    final bottom = bodyBottom;
    final rows = [
      for (final row in [...screen.rows, for (final (g, _) in screen.groups) g])
        if (rowRect(row) case final r when r.top >= top && r.bottom <= bottom)
          row,
    ]..sort((x, y) => rowRect(x).top.compareTo(rowRect(y).top));
    if (rows.length < 2) return;
    final from = rows[min((s.a * rows.length).floor(), rows.length - 1)];
    final to = rows[min((s.b * rows.length).floor(), rows.length - 1)];
    final id = [
      for (final c in app.order)
        if (app.shown(c) && !app.minimized.contains(c)) c,
    ].firstOrNull;
    final x = id == null ? null : tapTarget(from, id)?.dx;
    if (x == null) return;
    app.dragged = app.recAt(from.index)?.id;
    final start = Offset(x, rowRect(from).center.dy);
    final dy = rowRect(to).center.dy - start.dy + (s.n.isEven ? 8 : -8);
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      final gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      final steps = (dy.abs() / 8).ceil().clamp(1, 40);
      for (var i = 0; i < steps; i++) {
        await gesture.moveBy(Offset(0, dy / steps));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump(const Duration(milliseconds: 300));
      await gesture.up();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    } finally {
      debugDefaultTargetPlatformOverride = null;
      app.dragged = null;
    }
  }

  /// The user puts the cursor on a cell (a tap) and pastes one value.
  Future<void> _paste(_Step s) async {
    // A press on a view that still scrolls (the row of an edit coming into
    // view) reaches no cell, as in every Flutter list: the user clicks when
    // it stands still.
    while (vScroll.position.isScrollingNotifier.value ||
        hScroll.position.isScrollingNotifier.value) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final rows = rowsInView;
    if (rows.isEmpty) return;
    final row = rows[min((s.a * rows.length).floor(), rows.length - 1)];
    final rec = app.recAt(row.index);
    final columns = [
      for (final id in app.order)
        if (_editable.contains(id) &&
            app.shown(id) &&
            !app.minimized.contains(id) &&
            tapTarget(row, id) != null)
          id,
    ];
    // A disabled row takes no cursor: the keys would paste where it is.
    if (rec == null || app.disabled(rec) || columns.isEmpty) return;
    final id = columns[min((s.b * columns.length).floor(), columns.length - 1)];
    await tester.tapAt(tapTarget(row, id)!);
    await tester.pump(const Duration(milliseconds: 400));
    if (editorOpen) return;
    // A cell tap takes the keyboard focus to the table, from a filter box
    // too (ruling 3 on ix1, as a spreadsheet does): Ctrl+V pastes into
    // the table. A table whose cells take no press (no navigation, no
    // editing, no cell selection) has no cursor to paste at: a tap on it
    // is a tap on text, and the box keeps the focus and the paste.
    final table = tester.widget<MzSliverTable>(find.byType(MzSliverTable));
    if (table.navigation == null &&
        table.editing == null &&
        !(table.selection?.selectsCells ?? false)) {
      return;
    }
    clip = 'paste${s.n}';
    app.pasteInto = (rec.id, id);
    _reach('paste');
    final gate = clipGate = profile.pasteDuringRebuild ? Completer() : null;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    if (gate != null) {
      // While the clipboard answers: a parent rebuild (a clock), and with
      // keys the app reverses its rows (a live feed): the paste still
      // goes to the record pasted into.
      rebuild();
      await tester.pump();
      if (app.keyed && s.n.isOdd) {
        dataChanged(() => app.records = app.records.reversed.toList());
        await tester.pump();
      }
      clipGate = null;
      gate.complete();
      await tester.pump();
    }
    await tester.pump();
    if (gate != null && app.pasteInto != null) {
      app.fail(
        'paste-lost',
        'the user pasted into r${rec.id}/$id; no paste was reported',
      );
    }
    app.pasteInto = null;
  }

  String? _shownColumn(_Step s) {
    final shown = [
      for (final id in app.order)
        if (app.shown(id)) id,
    ];
    if (shown.length < 2) return null;
    return shown[min((s.b * shown.length).floor(), shown.length - 1)];
  }

  /// A column whose filter box shows (any column the table has with
  /// [any]).
  String? _filterable(_Step s, {bool any = false}) {
    final ids = [
      for (final id in app.order)
        if (app.shown(id) &&
            (any || filterBox(id).evaluate().isNotEmpty) &&
            !app.minimized.contains(id))
          id,
    ];
    if (ids.isEmpty) return null;
    final id = ids[min((s.a * ids.length).floor(), ids.length - 1)];
    if (any) return id;
    final rect = tester.getRect(filterBox(id));
    final view = tableRect;
    return rect.left >= view.left && rect.right <= view.right ? id : null;
  }

  /// A column change: by a new list, or (columns in a field) by an
  /// in-place edit of the kept list.
  void _column(_Step s, String id, VoidCallback change, {bool move = false}) {
    final a = app;
    final draft = a.draft;
    final wasShown = a.shown(id) && !a.minimized.contains(id);
    rebuild(() {
      change();
      if (move) {
        a.order.remove(id);
        a.order.insert(
          min((s.a * (a.order.length + 1)).floor(), a.order.length),
          id,
        );
      }
      if (!cfg.columnsInField) return;
      final list = s.inPlace ? a.kept : [...a.kept];
      final i = list.indexWhere((c) => (c as MzColumn).id == id);
      if (a.removed.contains(id)) {
        if (i >= 0) list.removeAt(i);
      } else if (move || i < 0) {
        final node = i >= 0 ? list.removeAt(i) : a.column(id);
        final place = [
          for (final o in a.order)
            if (!a.removed.contains(o)) o,
        ].indexOf(id);
        list.insert(place, node);
      } else {
        list[i] = (list[i] as MzColumn).copyWith(
          hidden: a.hidden.contains(id),
          minimized: a.minimized.contains(id),
        );
      }
      a.kept = list;
    });
    // The edit's column left: with the table's own controller its draft
    // must go (fx1, C7-2). Known open: by an in-place edit (A8C-2) and by
    // minimizing (L8-3).
    final leaves = wasShown && !(a.shown(id) && !a.minimized.contains(id));
    final byMinimize = a.minimized.contains(id) && a.shown(id);
    if (draft != null &&
        draft.column == id &&
        leaves &&
        !cfg.appController &&
        (profile.columnLeavesOwnDraft ||
            (!(s.inPlace && cfg.columnsInField) && !byMinimize))) {
      _leftColumn = id;
    }
  }

  Future<void> _startEdit(_Step s) async {
    final rows = rowsInView;
    if (rows.isEmpty) return;
    final row = rows[min((s.a * rows.length).floor(), rows.length - 1)];
    final columns = [
      for (final id in app.order)
        if (_editable.contains(id) &&
            app.shown(id) &&
            !app.minimized.contains(id) &&
            tapTarget(row, id) != null)
          id,
    ];
    if (columns.isEmpty || app.recAt(row.index) == null) return;
    final id = columns[min((s.b * columns.length).floor(), columns.length - 1)];
    await tester.tapAt(tapTarget(row, id)!);
    await tester.pump();
    if (!editorOpen) {
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pump();
    }
  }

  Future<void> _parentRebuild() async {
    // Let what was moving settle (the scrollbar fades, a filter reports).
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
    final p = await measureFrame(
      tester,
      () async => rebuild(),
      rows: tableRows,
    );
    // The app writes its editing, selection and style settings in build
    // (closures new each build): the header row builds its cells again in
    // its own layout (audit 8, P7-3 "mostly fixed": 1 layout, 1 paint).
    // The row of an open edit, kept mounted out of the view after it
    // moved there (new gx4 N3, its own profile), lays out again too.
    final keptEditRow =
        !profile.keptEditRowRebuild && _Screen(tester).keepsRowAway;
    final allowed = 1 + (keptEditRow ? 1 : 0);
    // The filter row shares the header's parent, and a row is never a
    // repaint boundary: it paints when the header does, and lays out never
    // (N2: no box lays out or paints again; before, about 90 and 140).
    final withHeader = cfg.filters && p.rowLayouts > 0 ? 1 : 0;
    if (p.rowLayouts > allowed ||
        p.rowPaints > allowed + withHeader ||
        (profile.filterRowRebuild && (p.layouts > 20 || p.paints > 30))) {
      app.fail(
        'parent-rebuild-cost',
        'a parent rebuild with nothing changed laid out ${p.rowLayouts} '
            'and painted ${p.rowPaints} rows (P7-2: none; the header 1, P7-3): '
            '$p',
      );
    }
  }

  // --- checks -------------------------------------------------------------

  _Violation? check() {
    final a = app;
    if (a.callbackViolation case final v?) return v;
    final ctrl = tableController;
    final screen = _Screen(tester);
    final editing = screen.editorField != null;

    // Drafts first: they say which cell the editor covers.
    final draft = ctrl.draft;
    final cell = draft.cell;
    final cursor = ctrl.cursor.value;
    final shownEditor = screen.editorRect;
    final editorRect = shownEditor != null && shownEditor.overlaps(screen.view)
        ? shownEditor
        : null;
    if (editing) {
      // The editor's row: the one at its height (a focused editor scrolled
      // out sideways stays mounted, outside its row's box); by the draft's
      // cell when it shows nowhere.
      final rect = editorRect;
      final row = rect == null
          ? null
          : screen.rows
                .where(
                  (row) =>
                      rowRect(row).top <= rect.center.dy &&
                      rect.center.dy < rowRect(row).bottom,
                )
                .firstOrNull;
      final text = screen.editorField!.controller.text;
      final column = cell?.column;
      if (column is! String) {
        return _Violation('editor-without-draft', 'an editor, no draft');
      }
      final index =
          row?.index ??
          (cell!.rowKey != null ? a.indexOfId(cell.rowKey!) : cell.row);
      final rec = index < 0 ? null : a.recAt(index);
      if (rec == null) {
        return _Violation(
          'editor-off-row',
          'an editor shows for row $index of ${a.entries.length}, no record',
        );
      }
      final expected = a.textOf(index, column);
      final d = a.draft;
      if (d != null &&
          d.column == column &&
          d.keyed == (cell!.rowKey != null) &&
          (d.keyed ? d.id == rec.id : d.row == index)) {
        if (text != d.text) {
          return _Violation('draft-text', '$d: the editor shows "$text"');
        }
        d
          ..id = rec.id
          ..row = index;
      } else {
        // A new edit (the user's F2, or a tap on the cursor's cell); the
        // old draft, if any, is gone. It starts from its cell's value.
        if (d != null && text == d.text && text != expected) {
          return _Violation(
            'draft-on-other-record',
            '$d shows on $rec/$column (row $index)',
          );
        }
        if (text != expected) {
          return _Violation(
            'editor-old-text',
            'an edit opened on $rec/$column shows "$text", not its value '
                '"$expected" (a gone draft came back)',
          );
        }
        a.draft = _Draft(
          rec.id,
          column,
          text,
          index,
          keyed: cell!.rowKey != null,
        );
      }
    } else if ((cell, a.draft) case (final cell?, final d?)
        when cell.rowKey == null &&
            !d.keyed &&
            cell.row == d.row &&
            cell.column == d.column) {
      // Its editor is scrolled out: without keys the draft is its place's.
      d.id = a.recAt(d.row)?.id ?? d.id;
    }
    if (cell != null && a.draft != null && cursor != null && cursor.active) {
      final d = a.draft!;
      // The key of an edit names its record (`MzCellEdit.rowId`), also when
      // the app stopped giving keys meanwhile.
      final index = cell.rowKey != null ? a.indexOfId(cell.rowKey!) : cell.row;
      if (cell.column == d.column &&
          index >= 0 &&
          a.recAt(index) != null &&
          (cell.rowKey != null ? a.recAt(index)!.id != d.id : index != d.row)) {
        return _Violation(
          'draft-on-other-record',
          '$d is held for ${a.recAt(index)} (row ${cell.row}, key '
              '${cell.rowKey})',
        );
      }
    }
    if (cell == null || cursor == null || !cursor.active) {
      if (!editing) a.draft = null;
    }
    if (cell != null && (cursor == null || !cursor.active)) {
      return _Violation(
        'draft-after-edit',
        'the cursor is not active (${cursor ?? 'none'}) and the draft of '
            '${cell.row}/${cell.column} (key ${cell.rowKey}) stays (A2)',
      );
    }
    if (_leftColumn case final left?) {
      _leftColumn = null;
      if (cell != null && cell.column == left) {
        return _Violation(
          'draft-column-left',
          "the edit's column $left left; the table's own controller keeps "
              'its draft',
        );
      }
    }

    // One row element per index (hx3 F1: a kept row a data update moved
    // still named its old index).
    final seen = <int>{};
    for (final i in screen.indexes) {
      if (!seen.add(i)) {
        return _Violation(
          'two-rows-one-index',
          'two data row elements carry index $i: ${screen.indexes}',
        );
      }
    }

    // Cells.
    for (final row in screen.rows) {
      if (row.index >= a.entries.length) {
        return _Violation(
          'row-out-of-range',
          'row ${row.index} shows; the app has ${a.entries.length}',
        );
      }
      final rec = a.recAt(row.index);
      if (rec == null) {
        return _Violation(
          'data-row-on-group',
          'data row ${row.index} shows where the app has '
              '${a.entries[row.index]}',
        );
      }
      for (final MapEntry(:key, :value) in row.debugCellTexts.entries) {
        if (key is! String || !_colIds.contains(key)) continue;
        if (!a.shown(key)) {
          return _Violation(
            'gone-column-paints',
            'row ${row.index} paints column $key, which is '
                '${a.removed.contains(key) ? 'removed' : 'hidden'}',
          );
        }
        if (a.minimized.contains(key)) continue;
        if (editorRect != null &&
            rowRect(row).top <= editorRect.center.dy &&
            editorRect.center.dy < rowRect(row).bottom &&
            cell?.column == key) {
          continue;
        }
        final expected = a.textOf(row.index, key);
        // A run of equal c1 values shows its value once, in its first row
        // (MzColumn.spanRows): a row paints it exactly when the row above
        // is no record or has another value (H10-1).
        if (cfg.merges && key == 'c1' && value == expected) {
          final above = row.index > 0 ? a.recAt(row.index - 1) : null;
          final aboveOpen =
              above != null && cfg.details && a.detailsOpen.contains(above.id);
          final joins =
              above != null && !aboveOpen && a.valueOf(above, key) == value;
          if (row.debugTextRects.containsKey(key) == joins) {
            final shows = joins
                ? 'paints its value inside the run above'
                : 'paints no value, as if it continued the row above';
            return _Violation(
              'merge-stale',
              'row ${row.index} ($rec) column c1 "$value" $shows (above: '
                  '${above == null ? 'no record' : a.valueOf(above, key)})',
            );
          }
        }
        if (value != expected) {
          final staged = a.pending[rec.id]?.containsKey(key) ?? false;
          return _Violation(
            staged ? 'staged-value-stale' : 'stale-cell',
            'row ${row.index} ($rec) column $key shows "$value"; the app '
            'has "$expected"',
          );
        }
      }
    }

    // Text asked of a column for a banner row (H9-4).
    if (a.textOnOtherRows.isNotEmpty) {
      final rows = [...a.textOnOtherRows];
      a.textOnOtherRows.clear();
      return _Violation(
        'text-of-custom-row',
        'column text was asked for rows $rows, which are banner rows',
      );
    }

    // Group rows: each shows its own group, its name and the app's
    // selection of its records (H9-3).
    for (final (row, label) in screen.groups) {
      final at = row.index;
      final entry = at < a.entries.length ? a.entries[at] : null;
      if (entry is! _G ||
          !(label ?? '').startsWith('${a.groupLabel(entry)} (${entry.count}')) {
        return _Violation(
          'group-row-stale',
          'group row $at shows "$label"; the app has ${entry ?? 'no row'}'
              '${entry is _G ? ' named ${a.groupLabel(entry)}' : ''}'
              '${entry is _G ? ' of ${entry.count}' : ''}',
        );
      }
      if (cfg.selection && row.selected != a.groupSelected(entry)) {
        return _Violation(
          'group-check-stale',
          'the checkbox of group row $at ($entry) shows ${row.selected}; the '
              "app's selection makes it ${a.groupSelected(entry)}",
        );
      }
    }

    // The footer's totals, a map the app changes in place (H9-5).
    if (cfg.footer == _Footer.totals && a.shown('c3')) {
      final footer = footerRow().evaluate().firstOrNull?.renderObject;
      if (footer is RenderMzTableRow) {
        final shown = footer.debugCellTexts['c3'];
        final expected = '${a.totals['c3']}';
        if (shown != null && !a.minimized.contains('c3') && shown != expected) {
          return _Violation(
            'footer-total-stale',
            'the footer shows "$shown" for c3; the app has $expected',
          );
        }
      }
    }

    // Widget cells and detail areas: each shows its own row's value, in
    // its own column, and a State stays in the column it was made for.
    for (final e in screen.built) {
      final rect = screen.shownRect(e);
      if (rect == null) {
        // A widget cell off screen (a cache row's): built for the row
        // that holds it, with the app's value, as the cache-area children
        // of a ListView are (audit 11, C11-1: a focused field there takes
        // typing).
        if (_staleOffscreenCell(e, a) case final v?) return v;
        continue;
      }
      final w = e.widget;
      _reach('${w.runtimeType} checked');
      if (w is _Detail) {
        final rec = a.recAt(w.row);
        if (rec == null ||
            rec.id != w.id ||
            !a.detailsOpen.contains(rec.id) ||
            w.label != a.label) {
          return _Violation(
            'detail-stale',
            'a detail area of r${w.id} (label ${w.label}) shows at row '
                '${w.row}, which is ${rec ?? 'no record'} (open: '
                '${a.detailsOpen}, label ${a.label})',
          );
        }
        continue;
      }
      if (w is _AppCell) {
        if (w.label != a.label) {
          return _Violation(
            'app-cell-stale',
            'the ${w.where} cell the app builds shows label ${w.label}; the '
                'app has ${a.label}',
          );
        }
        continue;
      }
      if (w is _BannerRow) {
        final entry = w.row < a.entries.length ? a.entries[w.row] : null;
        if (entry is! _Banner || entry.after != w.after) {
          return _Violation(
            'banner-stale',
            'the banner of r${w.after} shows at row ${w.row}, which is '
                '${entry ?? 'no row'}',
          );
        }
        continue;
      }
      final (column, index, text) = switch (w) {
        _StatefulCell(:final column, :final row, :final text) => (
          column,
          row,
          text,
        ),
        _PlainCell(:final column, :final row, :final text) => (
          column,
          row,
          text,
        ),
        _ => throw StateError('$w'),
      };
      if (!a.shown(column)) {
        return _Violation(
          'gone-column-builds',
          'a cell of column $column (hidden or removed) shows',
        );
      }
      if (e is StatefulElement &&
          (e.state as _StatefulCellState).bornIn != column) {
        return _Violation(
          'state-moved-column',
          'the State of a cell made for column '
              '${(e.state as _StatefulCellState).bornIn} shows in $column',
        );
      }
      final row = screen.rowAt(rect.center.dy);
      if (row == null || a.minimized.contains(column)) continue;
      final cellRect = row.debugCellRects[column]?.shift(
        row.localToGlobal(Offset.zero),
      );
      if (cellRect == null || !cellRect.inflate(1).contains(rect.center)) {
        return _Violation(
          'widget-cell-elsewhere',
          'the cell of row $index, column $column shows at $rect, outside '
              "its cell's rect $cellRect in row ${row.index}",
        );
      }
      final expected = a.textOf(row.index, column);
      if (index != row.index || text != expected) {
        return _Violation(
          'widget-cell-stale',
          'row ${row.index} column $column shows a cell built for row '
              '$index with "$text"; the app has "$expected"',
        );
      }
    }
    if (cfg.details) {
      final shown = {
        for (final e in screen.built)
          if (e.widget case _Detail(:final id) when screen.shownRect(e) != null)
            id,
      };
      for (final row in screen.rows) {
        final rec = a.recAt(row.index);
        final r = rowRect(row);
        if (rec == null ||
            !a.detailsOpen.contains(rec.id) ||
            r.bottom + _rowHeight > screen.view.bottom - 14) {
          continue;
        }
        if (!shown.contains(rec.id)) {
          return _Violation(
            'detail-missing',
            '$rec (row ${row.index}) is open, and its detail area shows '
                'nowhere',
          );
        }
      }
    }

    // Filters.
    for (final MapEntry(key: id, value: held) in a.heldFilters.entries) {
      try {
        void listener() {}
        held
          ..addListener(listener)
          ..removeListener(listener);
      } on Object catch (e) {
        return _Violation(
          'filter-controller-disposed',
          'the filter controller of $id that the app took is disposed: '
              '${'$e'.split('\n').first}',
        );
      }
      final expected = a.filterText[id] ?? '';
      if (held.text != expected) {
        return _Violation(
          'filter-controller-cleared',
          'the filter controller of $id that the app took holds '
              '"${held.text}", not "$expected"',
        );
      }
    }
    for (final MapEntry(key: id, value: box) in screen.boxes.entries) {
      final text = box.controller.text;
      final expected = a.filterText[id] ?? '';
      if (text != expected) {
        return _Violation(
          'filter-box-text',
          "column $id's filter box shows \"$text\", not \"$expected\"",
        );
      }
    }
    return null;
  }
}

/// Runs [steps] of an app [cfg] from a fresh tree; the first violation,
/// or null. [log] gets the steps run.
Future<_Violation?> _play(
  WidgetTester tester,
  _Profile profile,
  _Config cfg,
  List<_Step> steps,
) async {
  final run = _Run(tester, cfg, profile);
  final onError = FlutterError.onError;
  // A table that edits without row keys says so once and builds on
  // (mzDebugCheckRowKeys); the C7-1 checks run on such tables.
  FlutterError.onError = (details) {
    if ('${details.exception}'.contains('needs a key on every row')) return;
    onError?.call(details);
  };
  try {
    await run.mount();
    var v = _exception(tester) ?? run.check();
    if (v != null) return v;
    for (final s in steps) {
      try {
        await run.apply(s);
      } on Object catch (e) {
        return _Violation('exception', '$s threw: ${'$e'.split('\n').first}');
      }
      v = _exception(tester) ?? run.check();
      if (v != null) return _Violation(v.code, 'after $s: ${v.message}');
    }
    return null;
  } finally {
    FlutterError.onError = onError;
    await run.unmount();
    tester.takeException();
  }
}

_Violation? _exception(WidgetTester tester) {
  final e = tester.takeException();
  if (e == null) return null;
  return _Violation('exception', '$e'.split('\n').first);
}

/// The fewest of [steps] that still fail as [found] does (a greedy pass that
/// drops one step at a time).
Future<(List<_Step>, _Violation)> _shrink(
  WidgetTester tester,
  _Profile profile,
  _Config cfg,
  List<_Step> steps,
  _Violation found,
) async {
  var best = steps;
  var violation = found;
  var tries = 0;
  for (var changed = true; changed && tries < 300;) {
    changed = false;
    for (var i = best.length - 1; i >= 0 && tries < 300; i--) {
      final fewer = [...best]..removeAt(i);
      tries++;
      final v = await _play(tester, profile, cfg, fewer);
      if (v != null && v.code == violation.code) {
        best = fewer;
        violation = v;
        changed = true;
      }
    }
  }
  return (best, violation);
}

// ---- Profile: key pointers off screen (audit 9 H9-1, rule A9-2) ----------

/// A keyed `MzTable.builder` with no key index and no `dataVersion`: the
/// app swaps, moves and renames records the screen does not show (the
/// rows stamp holds), puts the cursor on keys off screen from code,
/// removes the cursor's record and brings it back far away, and the user
/// edits at the cursor (F2, typing, Enter). After every edit the editor
/// showed, and the end reports, the cursor key's own record at its
/// current index; a gone key ends the cursor, which does not come back
/// with the key: an edit never opens on or saves into another record.
void _keyPointersProfile() {
  testWidgets('contract fuzz: key pointers off screen (H9-1)', (tester) async {
    tester.view
      ..physicalSize = const Size(800, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final failures = <String>[];
    for (final seed in fuzzSeeds(30)) {
      final random = Random(seed);
      final ids = [for (var i = 0; i < 200; i++) i]..shuffle(random);
      final values = {for (final id in ids) id: 'v$id'};
      final ends = <MzCellEditEnd>[];
      final focus = FocusNode();
      final controller = MzTableController();
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox.fromSize(
                size: _tableSize,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    update = setState;
                    return MzTable.builder(
                      rowCount: ids.length,
                      rowKey: (i) => ids[i],
                      itemExtent: _rowHeight,
                      controller: controller,
                      focusNode: focus,
                      columns: [
                        MzColumn(
                          id: 'a',
                          title: 'A',
                          width: const MzColumnWidth.fixed(_columnWidth),
                          text: (i) => values[ids[i]]!,
                          editor: textEditor,
                        ),
                      ],
                      editing: MzTableEditing(
                        onEdit: (e) {
                          if (e is MzCellEditEnd) ends.add(e);
                        },
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();
      // Rows from here down are off screen (with the cache area).
      const far = 30;
      int farRow() => far + random.nextInt(ids.length - far);
      final gone = <int>[];
      final log = <String>[];
      steps:
      for (var n = 0; n < _stepCount; n++) {
        switch (random.nextInt(7)) {
          case 0:
            final (i, j) = (farRow(), farRow());
            log.add('swap $i $j');
            update(() {
              final t = ids[i];
              ids[i] = ids[j];
              ids[j] = t;
            });
          case 1:
            final (i, j) = (farRow(), farRow());
            log.add('move $i $j');
            update(() => ids.insert(j, ids.removeAt(i)));
          case 2:
            final id = ids[farRow()];
            log.add('rename $id');
            update(() => values[id] = '${values[id]}+');
          case 3:
            final i = random.nextInt(ids.length);
            log.add('cursor $i');
            controller.cursor.value = MzCellPosition(
              row: i,
              rowKey: ids[i],
              column: 'a',
            );
          case 4:
            // The cursor's record goes (off screen or not): its key is
            // gone, so the cursor ends (rule A9-2) or goes to the row that
            // takes its place (handsFocusOn), and the key comes back far
            // away later (case 5): the cursor never follows it.
            final key = controller.cursor.value?.rowKey;
            if (key == null || ids.length < far + 10) continue;
            log.add('remove $key');
            update(() => ids.remove(key));
            await tester.pump();
            // Ended, or handed to the row that took its place, by its key.
            final now = controller.cursor.value?.rowKey;
            if (now == key || (now != null && !ids.contains(now))) {
              failures.add('seed $seed: the gone key keeps the cursor ($log)');
              break steps;
            }
            gone.add(key as int);
          case 5:
            if (gone.isEmpty) continue;
            final key = gone.removeLast();
            final at = farRow();
            log.add('return $key at $at');
            update(() => ids.insert(at, key));
          case _:
            final key = controller.cursor.value?.rowKey;
            if (key == null) {
              // No cursor: F2 opens nothing, on no record.
              focus.requestFocus();
              await tester.pump();
              await tester.sendKeyEvent(LogicalKeyboardKey.f2);
              await tester.pumpAndSettle();
              if (find.byType(EditableText).evaluate().isNotEmpty) {
                failures.add('seed $seed: F2 without a cursor edits ($log)');
                break steps;
              }
              continue;
            }
            log.add('edit $key');
            ends.clear();
            focus.requestFocus();
            await tester.pump();
            await tester.sendKeyEvent(LogicalKeyboardKey.f2);
            await tester.pumpAndSettle();
            final editor = find.byType(EditableText);
            if (editor.evaluate().isEmpty) {
              failures.add('seed $seed: F2 opened no editor ($log)');
              break steps;
            }
            final shown = tester.widget<EditableText>(editor).controller.text;
            final old = values[key];
            await tester.enterText(editor, 'new$n');
            await tester.testTextInput.receiveAction(TextInputAction.done);
            await tester.pump();
            await tester.pump();
            final end = ends.lastOrNull;
            final (Object?, Object?, Object?, Object?) want = (
              old,
              ids.indexOf(key as int),
              key,
              old,
            );
            final (Object?, Object?, Object?, Object?) got = (
              shown,
              end?.row,
              end?.rowKey,
              end?.oldValue,
            );
            if (got != want) {
              failures.add('seed $seed: edit got $got, want $want ($log)');
              break steps;
            }
            update(() => values[key] = 'new$n');
        }
        await tester.pump();
      }
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
      focus.dispose();
      if (failures.length >= 3) break;
    }
    expect(failures, isEmpty, reason: failures.join('\n'));
  });
}

// --- Helpers from mz_table_screen_state_fuzz_test.dart ---
/// How the rows change while the menu or the tip is open.
enum _Change {
  insertAbove,
  insertBelow,
  removeOther,
  removeIt,
  value,
  reverse,
  none,
}

/// What a round of the second loop opens.
enum _Open { menu, menuByKey, columnMenu, columnDrag, editor, overflowTip }

/// How the rows or the columns change while it is open.
enum _Shift {
  groupAbove,
  removeRow,
  reverse,
  shorten,
  removeColumn,
  pinColumn,
  columnFront,
  none,
}

void _groupedAndColumns() {
  for (final seed in fuzzSeeds(40, first: 1000)) {
    testWidgets('seed $seed: grouped rows and columns, every pointer', (
      tester,
    ) async {
      final random = Random(seed);
      final keyed = random.nextBool();
      late StateSetter rebuild;
      var next = 100;
      // Strings are group rows, ints are data rows.
      var entries = <Object>[
        for (var i = 0; i < 3 + random.nextInt(5); i++) ...[
          'G$i',
          i * 2,
          i * 2 + 1,
        ],
      ];
      final short = <Object>{};
      var columnIds = ['a', 'b'];
      var pins = <Object, MzColumnPin>{};
      String textOf(Object id, Object r) => id == 'b' && !short.contains(r)
          ? 'b$r a long text the cell cuts off'
          : '$id$r';
      final acted = <Object>[];
      final hidden = <MzColumnHidingChange>[];
      final reorders = <MzColumnReorderEvent>[];
      final edits = <MzCellEditEnd>[];
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpApp(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 500,
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                final list = entries;
                return MzTable(
                  controller: controller,
                  columns: [
                    for (final id in columnIds)
                      MzColumn(
                        id: id,
                        title: id.toUpperCase(),
                        width: const MzColumnWidth.fixed(clipColumnWidth),
                        pin: pins[id] ?? MzColumnPin.none,
                        text: (i) => textOf(id, list[i]),
                        editor: keyed ? textEditor : null,
                      ),
                  ],
                  itemExtent: 30,
                  navigation: const MzTableNavigation.cells(),
                  editing: keyed
                      ? MzTableEditing(onEdit: onCommit(edits.add))
                      : null,
                  tooltips: const MzCellTooltips(
                    waitDuration: Duration.zero,
                    overflow: true,
                  ),
                  columnMenu: const MzColumnMenu(),
                  columnHiding: MzColumnHiding(onChanged: hidden.add),
                  columnReordering: MzColumnReordering(onReorder: reorders.add),
                  rowSwiping: MzRowSwiping(
                    end: [
                      MzSwipeAction(
                        label: 'Act',
                        onPressed: (index) => acted.add(list[index]),
                      ),
                    ],
                  ),
                  contextMenuBuilder: (context, details) =>
                      MzTableContextMenu(details: details),
                  delegate: MzTableBuilderDelegate(
                    rowCount: list.length,
                    rowKey: keyed ? (i) => list[i] : null,
                    indexOfRowKey: keyed ? list.indexOf : null,
                    rowKindAt: (i) => list[i] is String
                        ? const MzTableRowKind.group(level: 0)
                        : MzTableRowKind.row,
                    specialRowBuilder: (context, i, kind) => Text('${list[i]}'),
                  ),
                );
              },
            ),
          ),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(390, 590));
      Offset headerAt(int column) =>
          tester.getTopLeft(headerRow()) +
          Offset(column * clipColumnWidth + 20, 10);
      for (var round = 0; round < 4; round++) {
        // Each round starts from the two columns.
        rebuild(() => (columnIds, pins) = (['a', 'b'], {}));
        await tester.pumpAndSettle();
        final rows = [
          // The rows on screen.
          for (var i = 0; i < min(entries.length, 12); i++)
            if (entries[i] is int) i,
        ];
        final at = rows[random.nextInt(rows.length)];
        final r = entries[at];
        var open = _Open.values[random.nextInt(_Open.values.length)];
        if (open == _Open.editor && !keyed) open = _Open.menu;
        final shift = _Shift.values[random.nextInt(_Shift.values.length)];
        // The column the open state points at.
        final column = switch (open) {
          _Open.columnMenu || _Open.overflowTip => 'b',
          _ => 'a',
        };
        final log =
            'seed $seed round $round (${keyed ? 'keyed' : 'unkeyed'}): '
            '$open on row $at ($r) of $entries, $shift';
        TestGesture? drag;
        switch (open) {
          case _Open.menu:
            await clipTap(
              tester,
              at,
              0,
              buttons: kSecondaryButton,
              kind: PointerDeviceKind.mouse,
            );
            await tester.pumpAndSettle();
          case _Open.menuByKey:
            await clipTap(tester, at, 0);
            // A tap on the cursor's cell edits it: Escape leaves the edit.
            if (editorField.evaluate().isNotEmpty) {
              await sendKey(tester, LogicalKeyboardKey.escape);
            }
            await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
            await tester.sendKeyEvent(LogicalKeyboardKey.f10);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
            await tester.pumpAndSettle();
          case _Open.columnMenu:
            await tester.tapAt(
              headerAt(1),
              buttons: kSecondaryButton,
              kind: PointerDeviceKind.mouse,
            );
            await tester.pumpAndSettle();
            expect(find.text('Hide column'), findsOneWidget, reason: log);
          case _Open.columnDrag:
            drag = await tester.startGesture(
              headerAt(0),
              kind: PointerDeviceKind.mouse,
            );
            await drag.moveBy(const Offset(20, 0));
            await tester.pump();
            await drag.moveBy(const Offset(40, 0));
            await tester.pump();
          case _Open.editor:
            controller.cursor.value = MzCellPosition(
              row: at,
              rowKey: r,
              column: 'a',
              active: true,
            );
            await tester.pump();
            await tester.pump();
            expect(editorField, findsOneWidget, reason: log);
          case _Open.overflowTip:
            await mouse.moveTo(clipCellCenter(tester, at, 1));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 50));
            // A text the cell cuts off shows; one that fits does not.
            expect(
              find.text(textOf('b', r)),
              short.contains(r) ? findsNothing : findsOneWidget,
              reason: log,
            );
        }
        if (open == _Open.menu || open == _Open.menuByKey) {
          expect(find.text('Act'), findsOneWidget, reason: log);
        }
        rebuild(() {
          switch (shift) {
            case _Shift.groupAbove:
              entries = [...entries]
                ..insert(random.nextInt(at + 1), 'G${next++}');
            case _Shift.removeRow:
              entries = [...entries]..removeAt(random.nextInt(entries.length));
            case _Shift.reverse:
              entries = entries.reversed.toList();
            case _Shift.shorten:
              short.add(r);
            case _Shift.removeColumn:
              columnIds = [
                for (final id in columnIds)
                  if (id != column) id,
              ];
            case _Shift.pinColumn:
              pins = {column: MzColumnPin.leading};
            case _Shift.columnFront:
              columnIds = ['z', ...columnIds];
            case _Shift.none:
          }
        });
        await tester.pump();
        // Where the pointer's row is now: by key, or by index and kind.
        final now = keyed
            ? (entries.contains(r) ? r : null)
            : (at < entries.length && entries[at] is int ? entries[at] : null);
        switch (open) {
          case _Open.menu || _Open.menuByKey:
            await tester.pumpAndSettle();
            if (now == null) {
              expect(find.text('Act'), findsNothing, reason: '$log: gone');
            } else {
              acted.clear();
              await tester.tap(find.text('Act'));
              await tester.pumpAndSettle();
              expect(acted, [now], reason: log);
            }
          case _Open.columnMenu:
            await tester.pumpAndSettle();
            if (!columnIds.contains('b')) {
              expect(find.text('Hide column'), findsNothing, reason: log);
            } else {
              hidden.clear();
              await tester.tap(find.text('Hide column'));
              await tester.pumpAndSettle();
              expect(hidden.single.columnIds, ['b'], reason: log);
            }
          case _Open.columnDrag:
            reorders.clear();
            await drag!.up();
            await tester.pumpAndSettle();
            if (!columnIds.contains('a')) {
              expect(
                reorders.whereType<MzColumnReorderEnd>(),
                isEmpty,
                reason: log,
              );
            } else {
              final end = reorders.whereType<MzColumnReorderEnd>().single;
              if (!end.cancelled) {
                // The drop reads the app's column as it is now.
                expect(end.pin, pins['a'] ?? MzColumnPin.none, reason: log);
              }
            }
          case _Open.editor:
            edits.clear();
            if (editorField.evaluate().isNotEmpty) {
              await typeInEditor(tester, 'x');
              await submitEditor(tester);
            }
            for (final end in edits) {
              expect((end.rowKey, end.columnId), (r, 'a'), reason: log);
              expect(now, r, reason: '$log: an edit of a gone row');
            }
            await sendKey(tester, LogicalKeyboardKey.escape);
            // An edit whose cell is gone waits for it, which the next round
            // may bring back.
            controller.endEdit();
          case _Open.overflowTip:
            await tester.pump(const Duration(milliseconds: 300));
            await tester.pump();
            // A bubble says only a text a row shows now.
            final texts = {
              for (final e in entries)
                if (e is int) textOf('b', e),
            };
            final shown = find.textContaining(RegExp(r'^b\d')).evaluate();
            for (final text in shown.map((e) => (e.widget as Text).data)) {
              expect(texts, contains(text), reason: '$log: stale "$text"');
            }
        }
        await mouse.moveTo(const Offset(390, 590));
        await tester.tapAt(const Offset(390, 590));
        await tester.pumpAndSettle();
      }
    });
  }
}
