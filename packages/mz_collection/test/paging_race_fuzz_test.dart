// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

// Model-based fuzz test of paging and refresh races.
//
// A fake server answers each request from the request alone (remote filter,
// search and sort); the test decides when each answer arrives, in random
// order, and whether it fails. Random sequences of load, loadMore,
// loadChildren, refresh, refreshChildren, expansion, local and remote query
// changes and undoable edits run against a CollectionController. Whenever
// no request is pending, every loaded list (the top level and the children
// of each node) must be the first pages of the current query's answer, as
// many as its token says, with nothing lost, duplicated or stale; loading
// flags must have settled and every call must have completed.

import 'dart:async';
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/src/structure/group_id.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Row = ({String id, String? parent, int cat, int n, String label});

const _pageSize = 4;
const _words = ['alpha', 'beta', 'gamma', 'delta'];

/// The remote part of a query: what the server filters and sorts by.
typedef _Query = ({Set<int> cats, String search, SortOrder order});

String _describe(_Query q) =>
    'cats ${q.cats.toList()..sort()} search "${q.search}" order ${q.order}';

class _Server {
  _Server(math.Random random, {required this.tree}) {
    void addLevel(String? parent, int count, int depth) {
      for (var i = 0; i < count; i++) {
        final id = parent == null ? 'r$i' : '$parent/$i';
        rows.add((
          id: id,
          parent: parent,
          cat: random.nextInt(3),
          n: random.nextInt(6),
          label: '${_words[random.nextInt(_words.length)]} $i',
        ));
        if (tree && depth < 2 && random.nextInt(3) > 0) {
          addLevel(id, random.nextInt(10), depth + 1);
        }
      }
    }

    addLevel(null, tree ? 7 : 23, 0);
  }

  final bool tree;
  final rows = <_Row>[];

  bool hasChildren(String id) => rows.any((r) => r.parent == id);

  /// Every row of [context] ('trailing' for the top level) matching [q].
  List<_Row> list(String context, _Query q) {
    final parent = context == 'trailing' ? null : context;
    final matches = [
      for (final row in rows)
        if (row.parent == parent &&
            (q.cats.isEmpty || q.cats.contains(row.cat)) &&
            row.label.contains(q.search))
          row,
    ];
    if (q.order.isNone) return matches;
    final index = {for (var i = 0; i < rows.length; i++) rows[i].id: i};
    matches.sort((a, b) {
      final byN = q.order == SortOrder.ascending
          ? a.n.compareTo(b.n)
          : b.n.compareTo(a.n);
      return byN != 0 ? byN : index[a.id]!.compareTo(index[b.id]!);
    });
    return matches;
  }

  static _Query queryOf(PageRequest request) {
    final cats = <int>{
      for (final f in request.filters ?? const <FilterCriteria>[])
        if (f.id == 'cat') ...f.values.cast<int>(),
    };
    final sort = request.sort?.where((s) => s.id == 'n').firstOrNull;
    return (
      cats: cats,
      search: request.search ?? '',
      order: sort?.order ?? SortOrder.none,
    );
  }
}

class _Pending {
  _Pending(this.request, this.context, this.query);
  final PageRequest request;
  final String context;
  final _Query query;
  final completer = Completer<PageResponse<_Row>>();
}

class _Harness {
  _Harness(
    this.seed, {
    required this.tree,
    required this.omitParents,
    required this.sliced,
    this.initiallyExpanded = false,
    this.grouped = false,
  }) : random = math.Random(seed) {
    server = _Server(random, tree: tree);
    catFilter = Filter<_Row, int>(
      id: 'cat',
      test: (r, v) => r.cat == v,
      source: TransformSource.remote,
    );
    search = SearchFilter<_Row>.remote();
    evenFilter = Filter<_Row, bool>(
      id: 'even',
      test: (r, v) => r.n.isEven == v,
      singleSelect: true,
    );
    nSort = ValueSortOption<_Row, int>(
      id: 'n',
      sortIdentifier: (r) => r.n,
      source: TransformSource.remote,
      sortOrder: SortOrder.none,
    );
    labelSort = ValueSortOption<_Row, String>(
      id: 'label',
      sortIdentifier: (r) => r.label,
      sortOrder: SortOrder.none,
    );
    catGroup = GroupOption<_Row, int>(id: 'cat', valueBuilder: (r) => r.cat);
    group = GroupManager<_Row>(options: [catGroup]);
    if (grouped) group.add(catGroup);
    controller = CollectionController<_Row>(
      keyOf: (r) => r.id,
      parentKeyOf: tree ? (r) => r.parent : null,
      group: grouped ? group : null,
      initiallyExpanded: initiallyExpanded,
      defaultPageSize: _pageSize,
      filter: FilterManager(filters: [catFilter, search, evenFilter]),
      sort: SortManager(options: [nSort, labelSort])
        ..add(labelSort, silent: true),
      dataLoader: _load,
      sliceThreshold: sliced ? 3 : null,
      sliceBudget: Duration.zero,
    );
    edits = CollectionEdits(controller);
  }

  final int seed;
  final bool tree;
  final bool omitParents;

  /// Whether filter and sort changes rebuild in slices, so pages land
  /// while a rebuild is running.
  final bool sliced;

  /// Whether tree branches start expanded, so loaded children show at once.
  final bool initiallyExpanded;

  /// Whether a local grouping by category is in play (toggled on and off).
  final bool grouped;
  late final GroupOption<_Row, int> catGroup;
  late final GroupManager<_Row> group;
  final math.Random random;
  late final _Server server;
  late final Filter<_Row, int> catFilter;
  late final SearchFilter<_Row> search;
  late final Filter<_Row, bool> evenFilter;
  late final ValueSortOption<_Row, int> nSort;
  late final ValueSortOption<_Row, String> labelSort;
  late final CollectionController<_Row> controller;
  late final CollectionEdits<_Row> edits;

  final pending = <_Pending>[];
  final log = <String>[];
  int openCalls = 0;
  int localCount = 0;

  /// Server rows ever removed by an edit: they may be missing from a
  /// loaded page, and an undo may bring them back after a reload.
  final removedLocally = <String>{};

  /// Whether rows may be out of server order (an undo or redo re-inserted
  /// one at its old index).
  bool reordered = false;

  Future<PageResponse<_Row>> _load(PageRequest request) {
    final context = request.extra?['nodeId'] as String? ?? 'trailing';
    final call = _Pending(request, context, _Server.queryOf(request));
    pending.add(call);
    log.add(
      '  -> request ${call.context} ${request.token} '
      '${_describe(call.query)}',
    );
    return call.completer.future;
  }

  _Query get currentQuery => (
    cats: catFilter.values.toSet(),
    search: search.query,
    order: nSort.sortOrder,
  );

  void _track(String name, Future<void> Function() body) {
    log.add(name);
    openCalls++;
    // Errors are the loader's failures; the state records them.
    unawaited(
      Future.sync(body).then(
        (_) => openCalls--,
        onError: (Object _) => openCalls--,
      ),
    );
  }

  void _resolve(_Pending call, {required bool fail}) {
    pending.remove(call);
    if (fail) {
      log.add('  <- fail ${call.context} ${call.request.token}');
      call.completer.completeError(StateError('server down'));
      return;
    }
    final all = server.list(call.context, call.query);
    final token = call.request.token;
    final from = math.min(token is OffsetToken ? token.offset : 0, all.length);
    final end = math.min(from + call.request.limit, all.length);
    final page = [
      for (final row in all.sublist(from, end))
        if (omitParents && row.parent != null)
          (
            id: row.id,
            parent: null,
            cat: row.cat,
            n: row.n,
            label: row.label,
          )
        else
          row,
    ];
    log.add(
      '  <- ${call.context} $token: ${[for (final r in page) r.id]} '
      'of ${all.length}',
    );
    call.completer.complete(
      PageResponse(
        items: page,
        nextToken: end < all.length ? PageToken.offset(end) : PageToken.end,
        childHints: {
          for (final row in page)
            if (server.hasChildren(row.id)) row.id: true,
        },
      ),
    );
  }

  /// Keys of loaded nodes that may have children.
  List<String> get _branches => [
    for (final row in controller.sourceItems)
      if (server.hasChildren(row.id)) row.id,
  ];

  String? _pick(List<String> keys) =>
      keys.isEmpty ? null : keys[random.nextInt(keys.length)];

  Future<void> step() async {
    final roll = random.nextInt(100);
    if (roll < 30 && pending.isNotEmpty) {
      final call = pending[random.nextInt(pending.length)];
      _resolve(call, fail: random.nextInt(6) == 0);
    } else if (roll < 40) {
      _track('load', controller.load);
    } else if (roll < 45) {
      _track('refresh', () {
        // A refresh reloads every list from the server.
        reordered = false;
        return controller.refresh();
      });
    } else if (roll < 55 && tree) {
      final node = _pick(_branches);
      if (node != null) {
        _track('loadChildren $node', () => controller.loadChildren(node));
      }
    } else if (roll < 59 && tree) {
      final node = _pick(_branches);
      if (node != null) {
        _track('refreshChildren $node', () {
          return controller.refreshChildren(node);
        });
      }
    } else if (roll < 63 && tree) {
      final node = _pick(_branches);
      if (node != null && controller.root.findNode(node) != null) {
        final expanded = random.nextBool();
        log.add('setExpanded $node $expanded');
        controller.setExpanded(node, expanded: expanded);
      }
    } else if (roll < 68) {
      final cat = random.nextInt(3);
      log.add('toggle cat $cat');
      catFilter.toggle(cat);
    } else if (roll < 71) {
      final query = ['', 'a', 'et', 'gamma', 'ta'][random.nextInt(5)];
      log.add('search "$query"');
      search.query = query;
    } else if (roll < 75) {
      final order = SortOrder.values[random.nextInt(SortOrder.values.length)];
      log.add('remote sort $order');
      nSort.sortOrder = order;
    } else if (roll < 78) {
      log.add('local even filter');
      evenFilter.toggle(random.nextBool());
    } else if (roll < 81) {
      final order = SortOrder.values[random.nextInt(SortOrder.values.length)];
      log.add('local sort $order');
      labelSort.sortOrder = order;
    } else if (roll < 85) {
      final key = _pick([
        for (final row in controller.sourceItems)
          if (!controller.isTree || !server.hasChildren(row.id)) row.id,
      ]);
      if (key != null) {
        log.add('edit remove $key');
        edits.remove(key);
        removedLocally.add(key);
      }
    } else if (roll < 88) {
      final id = 'L${localCount++}';
      log.add('edit add $id');
      edits.add((id: id, parent: null, cat: 0, n: 0, label: 'local'));
    } else if (roll < 91) {
      final key = _pick([for (final r in controller.sourceItems) r.id]);
      if (key != null) {
        log.add('edit label $key');
        edits.setField(
          key,
          'label',
          'edited',
          read: (r) => r.label,
          write: (r, v) => (
            id: r.id,
            parent: r.parent,
            cat: r.cat,
            n: r.n,
            label: v! as String,
          ),
        );
      }
    } else if (roll < 95) {
      if (edits.canUndo) {
        reordered = true;
        // Not awaited: edits and further undos may overlap it.
        _track('undo', edits.undo);
      }
    } else if (roll < 97) {
      if (edits.canRedo) {
        reordered = true;
        _track('redo', edits.redo);
      }
    } else if (roll < 98) {
      if (random.nextBool()) {
        final key = _pick([for (final r in controller.sourceItems) r.id]);
        if (key != null) {
          log.add('select $key');
          controller.selection.select(key);
        }
      } else if (grouped && random.nextBool()) {
        log.add('toggle grouping');
        if (group.isEmpty) {
          group.add(catGroup);
        } else {
          group.clear();
        }
      } else {
        log.add('restore captured state');
        controller.restoreState(controller.captureState());
      }
    } else if (roll < 99 && random.nextInt(4) == 0) {
      log.add('clear');
      controller.clear();
    } else {
      final call = pending.isEmpty ? null : pending.last;
      if (call != null) _resolve(call, fail: false);
    }
    await _flush();
  }

  Future<void> _flush() async {
    for (var i = 0; i < 4; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<void> drain() async {
    while (pending.isNotEmpty) {
      _resolve(pending.first, fail: false);
      await _flush();
    }
  }

  String? _parentOf(_Row row) => controller.parentKeyOf(row);

  /// Checks the invariants that hold when no request is pending.
  Future<void> checkQuiescent() async {
    await controller.whenSettled();
    final pagination = controller.pagination;
    expect(openCalls, 0, reason: 'every load call completes');
    for (final id in pagination.ids) {
      expect(pagination.isLoading(id), isFalse, reason: '$id still loading');
    }
    final q = currentQuery;
    final present = {for (final r in controller.sourceItems) r.id};
    // Each loaded list is the first pages of its current server answer.
    final contexts = <String>{
      'trailing',
      for (final row in controller.sourceItems) ?_parentOf(row),
      for (final id in pagination.ids)
        if (id != 'trailing' && id != 'leading') id,
    };
    for (final context in contexts) {
      final actual = [
        for (final row in controller.sourceItems)
          if ((_parentOf(row) ?? 'trailing') == context &&
              !row.id.startsWith('L'))
            row.id,
      ];
      if (context != 'trailing' && !present.contains(context)) {
        expect(
          actual.where((k) => !removedLocally.contains(k)),
          isEmpty,
          reason: 'children of $context, which is not loaded',
        );
        continue;
      }
      final token = pagination.getToken(context);
      final all = [for (final r in server.list(context, q)) r.id];
      final int count;
      if (token is OffsetToken) {
        count = token.offset;
      } else if (token.isEnd) {
        count = all.length;
      } else {
        count = 0;
      }
      if (token.isEmpty) {
        // Nothing loaded since a reset: rows left by a failed refresh stay
        // until the next load replaces them.
        continue;
      }
      final expected = all.take(count).toList();
      final missing = expected
          .where((k) => !actual.contains(k))
          .where((k) => !removedLocally.contains(k));
      final extra = actual
          .where((k) => !expected.contains(k))
          .where((k) => !removedLocally.contains(k));
      expect(
        [...missing],
        isEmpty,
        reason:
            '$context lost rows (token $token, query ${_describe(q)}): '
            'expected $expected, actual $actual',
      );
      expect(
        [...extra],
        isEmpty,
        reason:
            '$context holds rows outside its pages (token $token, query '
            '${_describe(q)}): expected $expected, actual $actual',
      );
      if (!reordered) {
        expect(
          actual,
          expected.where(actual.contains).toList(),
          reason: '$context is out of server order',
        );
      }
    }
    // The selection holds stored rows, and the item of each row that left with
    // the query before.
    final selection = controller.selection;
    expect(
      [
        for (final key in selection.allSelected)
          if (!present.contains(key) && selection.itemOf(key) == null) key,
      ],
      isEmpty,
      reason: 'selection ${selection.allSelected} outside $present',
    );
    // Each category section holds exactly its visible rows.
    if (!tree && group.isNotEmpty && grouped) {
      for (final section in controller.root.children) {
        expect(
          section.flattenedItems.map((r) => '${r.cat}').toSet(),
          anyOf(isEmpty, {groupKeyOf(section.id)}),
          reason: 'section ${section.id}',
        );
      }
      expect(
        controller.root.children.fold<int>(
          0,
          (sum, n) => sum + n.flattenedLength,
        ),
        controller.items.length,
        reason: 'section sizes add up to the visible rows',
      );
    }
    // The structure shows the stored rows that pass the local filter.
    final visible = [for (final r in controller.items) r.id];
    expect(visible.toSet().length, visible.length, reason: 'duplicate rows');
    if (!tree) {
      final kept = [
        for (final r in controller.sourceItems)
          if (evenFilter.isEmpty || evenFilter.values.contains(r.n.isEven))
            r.id,
      ];
      expect(visible.toSet(), kept.toSet(), reason: 'visible rows');
    } else {
      expect(present.containsAll(visible), isTrue);
      // A branch shows its loaded children exactly when it is expanded.
      final projection = CollectionProjection<_Row>(controller: controller);
      try {
        final n = projection.totalSlots;
        for (var i = 0; i < n; i++) {
          final id = projection.getItem(i)!.id;
          final node = controller.root.findNode(id);
          final childShown =
              i + 1 < n &&
              projection.depthAt(i + 1) == projection.depthAt(i) + 1;
          expect(
            childShown,
            node != null &&
                node.isExpanded &&
                (node.children.isNotEmpty || node.isNotEmpty),
            reason:
                'children of $id (expanded ${node?.isExpanded}, '
                'initially $initiallyExpanded)',
          );
        }
      } finally {
        projection.dispose();
      }
    }
  }
}

void main() {
  for (final (tree, omitParents, sliced, expanded, grouped) in [
    (false, false, false, false, false),
    (false, false, true, false, false),
    (true, false, false, false, false),
    (true, true, false, false, false),
    (true, false, true, false, false),
    (true, false, false, true, false),
    (true, true, true, true, false),
    (false, false, false, false, true),
    (false, false, true, false, true),
    (true, false, false, true, true),
  ]) {
    final mode =
        (tree
            ? (omitParents ? 'lazy tree, children without parent ids' : 'tree')
            : 'flat list') +
        (sliced ? ', sliced rebuilds' : '') +
        (expanded ? ', initially expanded' : '') +
        (grouped ? ', grouped' : '');
    for (final seed in fuzzSeeds(40)) {
      test('paging races, $mode, seed $seed', () async {
        final h = _Harness(
          seed,
          tree: tree,
          omitParents: omitParents,
          sliced: sliced,
          initiallyExpanded: expanded,
          grouped: grouped,
        );
        addTearDown(() {
          h.edits.dispose();
          h.controller.dispose();
          h.group.dispose();
        });
        try {
          for (var i = 0; i < 160; i++) {
            await h.step();
            if (h.pending.isEmpty) await h.checkQuiescent();
          }
          await h.drain();
          await h.checkQuiescent();
        } on TestFailure {
          // ignore: avoid_print, the log is the reproduction.
          print(h.log.skip(math.max(0, h.log.length - 60)).join('\n'));
          rethrow;
        }
      });
    }
  }
}
