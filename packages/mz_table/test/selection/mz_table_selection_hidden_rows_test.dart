// "Select all" and the boxes of groups speak for the rows that closed groups
// and tree branches hide, where the delegate names their keys.

import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/selection/mz_checkbox_column.dart';

import '../support/fuzz_seeds.dart';
import '../support/table_harness.dart';

/// A group (its [id] starts with `g`) or a data row, with what is under it.
class _Node {
  _Node(this.id, [this.children = const []]);

  final String id;
  final List<_Node> children;
  bool open = true;
  bool enabled = true;

  bool get isGroup => id.startsWith('g');

  /// The data rows under this one, shown or not.
  Iterable<_Node> get below => [
    for (final child in children) ...[
      if (!child.isGroup) child,
      ...child.below,
    ],
  ];
}

typedef _Shown = ({_Node node, int depth});

class _Outline {
  _Outline(this.roots);

  /// Groups in groups, and in the last one a tree.
  factory _Outline.mixed() => _Outline([
    _Node('g1', [
      _Node('g11', [_Node('a'), _Node('b')]),
      _Node('g12', [_Node('c')]),
    ]),
    _Node('g2', [
      _Node('d', [
        _Node('e', [_Node('f')]),
        _Node('h'),
      ]),
      _Node('i'),
    ]),
    _Node('j'),
  ]);

  final List<_Node> roots;
  final FocusNode focus = FocusNode();
  final ValueNotifier<int> _changes = ValueNotifier(0);
  final List<MzRowSelectionChange> asked = [];
  MzSelectedRows ticked = MzSelectedRows.none;

  Iterable<_Node> get rows => _Node('g', roots).below;

  Iterable<String> get enabled => [
    for (final row in rows)
      if (row.enabled) row.id,
  ];

  List<_Shown> get shown {
    final out = <_Shown>[];
    void show(List<_Node> nodes, int depth) {
      for (final node in nodes) {
        out.add((node: node, depth: depth));
        if (node.open) show(node.children, depth + 1);
      }
    }

    show(roots, 0);
    return out;
  }

  _Node operator [](String id) {
    _Node? find(List<_Node> nodes) {
      for (final node in nodes) {
        if (node.id == id) return node;
        if (find(node.children) case final found?) return found;
      }
      return null;
    }

    return find(roots)!;
  }

  bool? stateOf(Iterable<String> keys) {
    final on = keys.where(ticked.contains).length;
    return on == 0 ? false : (on == keys.length ? true : null);
  }

  Iterable<String> keysOf(_Node group) => [
    for (final row in group.below)
      if (row.enabled) row.id,
  ];

  MzTableDelegate _delegate() {
    final shown = this.shown;
    return MzTableBuilderDelegate(
      rowCount: shown.length,
      rowKey: (i) => shown[i].node.id,
      isRowEnabled: (i) => shown[i].node.enabled,
      rowKindAt: (i) => shown[i].node.isGroup
          ? MzTableRowKind.group(level: shown[i].depth)
          : MzTableRowKind.row,
      groupRowOf: (i) {
        for (var at = i - 1; at >= 0; at--) {
          final (:node, :depth) = shown[at];
          if (node.isGroup && depth < shown[i].depth) return at;
        }
        return null;
      },
      groupAt: (i) => !shown[i].node.isGroup
          ? null
          : MzTableGroup(
              key: shown[i].node.id,
              columnId: 'x',
              value: shown[i].node.id,
              depth: shown[i].depth,
              count: shown[i].node.below.length,
              collapsed: !shown[i].node.open,
              selected: stateOf(keysOf(shown[i].node)),
            ),
      treeAt: (i) => shown[i].node.isGroup
          ? null
          : MzTreeNode(
              depth: shown[i].depth,
              hasChildren: shown[i].node.children.isNotEmpty,
              expanded: shown[i].node.open,
            ),
      hiddenRowKeys: (start, end) => [
        for (final (:node, depth: _) in shown.getRange(start, end))
          if (!node.open) ...keysOf(node),
      ],
    );
  }

  Future<void> pump(WidgetTester tester) {
    addTearDown(focus.dispose);
    addTearDown(_changes.dispose);
    return pumpApp(
      tester,
      ValueListenableBuilder(
        valueListenable: _changes,
        builder: (context, _, _) => MzTable(
          delegate: _delegate(),
          focusNode: focus,
          autofocus: true,
          itemExtent: 40,
          grouping: const MzTableGrouping(pinned: false),
          tree: const MzTableTree(column: 'x'),
          navigation: const MzTableNavigation.rows(),
          columns: [MzColumn(id: 'x', text: (i) => '$i')],
          selection: MzTableSelection.rows(
            selected: ticked,
            onChanged: (change) {
              asked.add(change);
              ticked = change.applyTo(ticked);
              _changes.value++;
            },
            checkboxColumn: const MzCheckboxColumn(),
          ),
        ),
      ),
      size: const Size(400, 700),
    );
  }

  Future<void> refresh(WidgetTester tester) {
    _changes.value++;
    return tester.pump();
  }

  Future<void> _tap(WidgetTester tester, Offset at) async {
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> tapHeaderBox(WidgetTester tester) =>
      _tap(tester, tester.getCenter(find.byType(MzSelectAllCheckbox)));

  Future<void> tapBoxOf(WidgetTester tester, String id) {
    final header = tester.getRect(find.byType(MzSelectAllCheckbox));
    final row = shown.indexWhere((row) => row.node.id == id);
    return _tap(tester, Offset(20, header.bottom + 40 * row + 20));
  }

  Future<void> selectAllByKey(WidgetTester tester) async {
    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }
}

MzSelectAllCheckboxScope _box(WidgetTester tester) =>
    tester.widget(find.byType(MzSelectAllCheckboxScope));

void main() {
  for (final byKey in [false, true]) {
    testWidgets('with every group closed ${byKey ? 'Ctrl+A' : 'the header box'}'
        ' ticks the enabled rows in them', (tester) async {
      final it = _Outline.mixed()..['c'].enabled = false;
      for (final group in it.roots) {
        group.open = false;
      }
      await it.pump(tester);
      expect(_box(tester).value, isFalse);
      await (byKey ? it.selectAllByKey(tester) : it.tapHeaderBox(tester));
      expect(it.asked.single.scope, MzSelectAllScope.loaded);
      expect(it.ticked.keys, {'a', 'b', 'd', 'e', 'f', 'h', 'i', 'j'});
      expect(_box(tester).value, isTrue);

      // Opened, the rows are ticked and the box stays full.
      for (final group in it.roots) {
        group.open = true;
      }
      await it.refresh(tester);
      expect(_box(tester).value, isTrue);
      // One group closed again, a row elsewhere unticked: some.
      it['g1'].open = false;
      await it.refresh(tester);
      await it.tapBoxOf(tester, 'i');
      expect(_box(tester).value, isNull);
      // The box takes the hidden ones back too.
      await it.tapHeaderBox(tester);
      await it.tapHeaderBox(tester);
      expect(it.ticked.isEmpty, isTrue);
      expect(_box(tester).value, isFalse);
    });
  }

  testWidgets('a closed branch counts for the header box', (tester) async {
    final it = _Outline.mixed();
    await it.pump(tester);
    await it.tapHeaderBox(tester);
    it['d'].open = false;
    it.ticked = MzSelectedRows({...it.ticked.keys}..remove('f'));
    await it.refresh(tester);
    expect(_box(tester).value, isNull);
    it.ticked = const MzSelectedRows({'f'});
    await it.refresh(tester);
    expect(_box(tester).value, isNull, reason: 'only a hidden row is ticked');
    it.ticked = const MzSelectedRows.allExcept({'f'});
    await it.refresh(tester);
    expect(_box(tester).value, isNull);
  });

  testWidgets('the box of a closed group names its rows', (tester) async {
    final it = _Outline.mixed()
      ..['g11'].open = false
      ..['b'].enabled = false;
    await it.pump(tester);
    await it.tapBoxOf(tester, 'g11');
    expect(it.ticked.keys, {'a'});
    await it.tapBoxOf(tester, 'g1');
    expect(it.ticked.keys, {'a', 'c'});
    await it.tapBoxOf(tester, 'g1');
    expect(it.ticked.isEmpty, isTrue);
  });

  testWidgets('the box of the last group leaves out the rows in no group', (
    tester,
  ) async {
    final it = _Outline.mixed();
    await it.pump(tester);
    await it.tapBoxOf(tester, 'g2');
    expect(it.ticked.keys, {'d', 'e', 'f', 'h', 'i'});
  });

  testWidgets('with only disabled rows, all hidden, there is none to select', (
    tester,
  ) async {
    final it = _Outline.mixed();
    for (final row in it.rows) {
      row.enabled = false;
    }
    for (final group in it.roots) {
      group.open = false;
    }
    await it.pump(tester);
    expect(_box(tester).enabled, isFalse);
    await it.selectAllByKey(tester);
    await it.tapHeaderBox(tester);
    expect(it.asked, isEmpty);
    it['a'].enabled = true;
    await it.refresh(tester);
    expect(_box(tester).enabled, isTrue);
  });

  testWidgets('ticks are the same whatever is closed, and the header box '
      'counts them all', (tester) async {
    for (final seed in fuzzSeeds(12)) {
      final random = Random(seed);
      final it = _Outline.mixed();
      await it.pump(tester);
      var ticks = <Object>{};
      final log = <String>['seed $seed'];
      for (var step = 0; step < 25; step++) {
        final all = it.enabled.toSet();
        final shown = it.shown;
        final node = shown[random.nextInt(shown.length)].node;
        switch (random.nextInt(7)) {
          case 0:
            log.add('header box');
            final full = all.isNotEmpty && ticks.containsAll(all);
            ticks = full ? ticks.difference(all) : {...ticks, ...all};
            await it.tapHeaderBox(tester);
          case 1:
            log.add('Ctrl+A');
            ticks = {...ticks, ...all};
            await it.selectAllByKey(tester);
          case 2 || 3 when node.children.isNotEmpty:
            log.add('fold ${node.id}');
            node.open = !node.open;
            await it.refresh(tester);
          case 4:
            log.add('disable ${node.id}');
            if (!node.isGroup) node.enabled = !node.enabled;
            await it.refresh(tester);
          default:
            log.add('box of ${node.id}');
            final keys = node.isGroup
                ? it.keysOf(node).toSet()
                : {if (node.enabled) node.id};
            final full = keys.isNotEmpty && ticks.containsAll(keys);
            ticks = full ? ticks.difference(keys) : {...ticks, ...keys};
            await it.tapBoxOf(tester, node.id);
        }
        expect(it.ticked.keys, ticks, reason: '$log');
        expect(_box(tester).value, it.stateOf(it.enabled), reason: '$log');
        expect(_box(tester).enabled, it.enabled.isNotEmpty, reason: '$log');
      }
      await tester.pumpWidget(const SizedBox());
    }
  });
}
