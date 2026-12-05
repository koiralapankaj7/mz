// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

// Model-based fuzz test of the paging races paging_race_fuzz_test.dart
// leaves out: per-group paging (a first page with a few rows per group and
// a child hint per group, then loadChildren(groupId) per group) and the
// leading edge (pages before an anchor, prepended), each with a remote
// filter, a TransformSource.combined filter (applied by the server and
// again locally) and a local sort.
//
// The test decides when each answer arrives and whether it fails. Whenever
// no request is pending, the stored rows must be exactly what the loaded
// tokens say the server delivered for the current query, in server order,
// and the visible rows those that pass the local half of the filters.

import 'dart:async';
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Row = ({String id, String dept, int cat, int tier});

const _pageSize = 3;
const _perGroup = 2;
const _depts = ['eng', 'ops', 'hr', 'qa'];

typedef _Query = ({Set<int> cats, Set<int> tiers});

class _Pending {
  _Pending(this.request, this.query);
  final PageRequest request;
  final _Query query;
  final completer = Completer<PageResponse<_Row>>();
  String? get group => request.extra?['nodeId'] as String?;
}

enum _Mode { groups, leading }

class _Harness {
  _Harness(this.seed, this.mode) : random = math.Random(seed) {
    final count = 14 + random.nextInt(16);
    for (var i = 0; i < count; i++) {
      rows.add((
        id: 'r$i',
        dept: _depts[random.nextInt(_depts.length)],
        cat: random.nextInt(3),
        tier: random.nextInt(2),
      ));
    }
    anchor = random.nextInt(count);
    catFilter = Filter<_Row, int>(
      id: 'cat',
      test: (r, v) => r.cat == v,
      source: TransformSource.remote,
    );
    tierFilter = Filter<_Row, int>(
      id: 'tier',
      test: (r, v) => r.tier == v,
      source: TransformSource.combined,
    );
    idSort = ValueSortOption<_Row, String>(
      id: 'id',
      sortIdentifier: (r) => r.id,
      sortOrder: SortOrder.none,
    );
    group = GroupManager<_Row>(
      options: [
        GroupOption<_Row, String>(id: 'dept', valueBuilder: (r) => r.dept),
      ],
    );
    controller = CollectionController<_Row>(
      keyOf: (r) => r.id,
      defaultPageSize: _pageSize,
      filter: FilterManager(filters: [catFilter, tierFilter]),
      sort: SortManager(options: [idSort])..add(idSort, silent: true),
      group: mode == _Mode.groups ? group : null,
      dataLoader: _load,
    );
  }

  final int seed;
  final _Mode mode;
  final math.Random random;
  final rows = <_Row>[];
  late final int anchor;
  late final Filter<_Row, int> catFilter;
  late final Filter<_Row, int> tierFilter;
  late final ValueSortOption<_Row, String> idSort;
  late final GroupManager<_Row> group;
  late final CollectionController<_Row> controller;

  final pending = <_Pending>[];
  final log = <String>[];
  int openCalls = 0;

  _Query get currentQuery =>
      (cats: catFilter.values.toSet(), tiers: tierFilter.values.toSet());

  List<_Row> answer(_Query q) => [
    for (final row in rows)
      if ((q.cats.isEmpty || q.cats.contains(row.cat)) &&
          (q.tiers.isEmpty || q.tiers.contains(row.tier)))
        row,
  ];

  static _Query _queryOf(PageRequest request) {
    Set<int> values(String id) => {
      for (final f in request.filters ?? const <FilterCriteria>[])
        if (f.id == id) ...f.values.cast<int>(),
    };
    return (cats: values('cat'), tiers: values('tier'));
  }

  Future<PageResponse<_Row>> _load(PageRequest request) {
    final call = _Pending(request, _queryOf(request));
    pending.add(call);
    log.add(
      '  -> ${call.group ?? request.edge.id} ${request.token} '
      'cats ${call.query.cats} tiers ${call.query.tiers}',
    );
    return call.completer.future;
  }

  void _resolve(_Pending call, {required bool fail}) {
    pending.remove(call);
    final label = call.group ?? call.request.edge.id;
    if (fail) {
      log.add('  <- fail $label ${call.request.token}');
      call.completer.completeError(StateError('server down'));
      return;
    }
    final all = answer(call.query);
    final token = call.request.token;
    final offset = token is OffsetToken ? token.offset : null;
    final List<_Row> page;
    final int? next;
    Map<String, bool>? hints;
    if (call.group case final dept?) {
      final inGroup = [
        for (final r in all)
          if (r.dept == dept) r,
      ];
      final from = math.min(offset ?? _perGroup, inGroup.length);
      final end = math.min(from + call.request.limit, inGroup.length);
      page = inGroup.sublist(from, end);
      next = end < inGroup.length ? end : null;
    } else if (mode == _Mode.groups && token.isEmpty) {
      final byDept = <String, List<_Row>>{};
      for (final r in all) {
        (byDept[r.dept] ??= []).add(r);
      }
      page = [for (final list in byDept.values) ...list.take(_perGroup)];
      next = null;
      hints = {
        for (final MapEntry(:key, :value) in byDept.entries)
          key: value.length > _perGroup,
      };
    } else if (call.request.edge == PaginationEdge.leading) {
      final end = math.min(offset ?? anchor, all.length);
      final from = math.max(0, end - call.request.limit);
      page = all.sublist(from, end);
      next = from > 0 ? from : null;
    } else {
      final from = math.min(offset ?? anchor, all.length);
      final end = math.min(from + call.request.limit, all.length);
      page = all.sublist(from, end);
      next = end < all.length ? end : null;
    }
    log.add('  <- $label $token: ${[for (final r in page) r.id]} next $next');
    call.completer.complete(
      PageResponse(
        items: page,
        nextToken: next == null ? PageToken.end : PageToken.offset(next),
        childHints: hints,
      ),
    );
  }

  void _track(String name, Future<void> Function() body) {
    log.add(name);
    openCalls++;
    unawaited(
      Future.sync(body).then(
        (_) => openCalls--,
        onError: (Object _) => openCalls--,
      ),
    );
  }

  Future<void> step() async {
    final roll = random.nextInt(100);
    if (roll < 35 && pending.isNotEmpty) {
      _resolve(
        pending[random.nextInt(pending.length)],
        fail: random.nextInt(6) == 0,
      );
    } else if (roll < 47) {
      _track('load', controller.load);
    } else if (roll < 52) {
      final edge = mode == _Mode.leading && random.nextBool()
          ? PaginationEdge.leading
          : PaginationEdge.trailing;
      _track('refresh ${edge.id}', () => controller.refresh(edge: edge));
    } else if (roll < 66) {
      if (mode == _Mode.leading) {
        _track(
          'load leading',
          () => controller.load(edge: PaginationEdge.leading),
        );
      } else {
        final dept = _depts[random.nextInt(_depts.length)];
        _track('loadChildren $dept', () => controller.loadChildren(dept));
      }
    } else if (roll < 74) {
      final cat = random.nextInt(3);
      log.add('toggle cat $cat');
      catFilter.toggle(cat);
    } else if (roll < 82) {
      final tier = random.nextInt(2);
      log.add('toggle tier $tier (combined)');
      tierFilter.toggle(tier);
    } else if (roll < 87) {
      final order = SortOrder.values[random.nextInt(SortOrder.values.length)];
      log.add('local sort $order');
      idSort.sortOrder = order;
    } else if (roll < 90) {
      log.add('restore captured state');
      controller.restoreState(controller.captureState());
    } else if (roll < 92 && mode == _Mode.groups) {
      final dept = _depts[random.nextInt(_depts.length)];
      log.add('toggle collapse $dept');
      controller.root.findNode(dept)?.toggle();
    } else if (pending.isNotEmpty) {
      _resolve(pending.last, fail: false);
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

  int? _offset(PageToken token, {required int ifEnd}) {
    if (token is OffsetToken) return token.offset;
    if (token.isEnd) return ifEnd;
    return null;
  }

  Future<void> checkQuiescent() async {
    await controller.whenSettled();
    final pagination = controller.pagination;
    expect(openCalls, 0, reason: 'every load call completes');
    for (final id in pagination.ids) {
      expect(pagination.isLoading(id), isFalse, reason: '$id still loading');
    }
    final q = currentQuery;
    final all = answer(q);
    final actual = [for (final r in controller.sourceItems) r.id];
    final List<String> expected;
    if (mode == _Mode.leading) {
      final lead = pagination.getToken(PaginationEdge.leading.id);
      final trail = pagination.getToken(PaginationEdge.trailing.id);
      // Nothing loaded since a reset: rows a failed refresh left stay
      // until the next load replaces them.
      if (lead.isEmpty && trail.isEmpty) return;
      final from = _offset(lead, ifEnd: 0) ?? math.min(anchor, all.length);
      final to =
          _offset(trail, ifEnd: all.length) ?? math.min(anchor, all.length);
      expected = [for (final r in all.sublist(from, to)) r.id];
      expect(
        actual,
        expected,
        reason:
            'rows between the edges (leading $lead, trailing $trail, '
            'anchor $anchor)',
      );
    } else {
      final top = pagination.getToken(PaginationEdge.trailing.id);
      if (top.isEmpty) return;
      expected = [];
      final byDept = <String, List<_Row>>{};
      for (final r in all) {
        (byDept[r.dept] ??= []).add(r);
      }
      for (final dept in _depts) {
        final inGroup = byDept[dept] ?? const <_Row>[];
        final count =
            _offset(pagination.getToken(dept), ifEnd: inGroup.length) ??
            math.min(_perGroup, inGroup.length);
        final want = [for (final r in inGroup.take(count)) r.id];
        final have = [
          for (final r in controller.sourceItems)
            if (r.dept == dept) r.id,
        ];
        expect(
          have,
          want,
          reason: 'group $dept (token ${pagination.getToken(dept)}, top $top)',
        );
        expected.addAll(want);
      }
      expect(actual.toSet(), expected.toSet(), reason: 'stored rows');
    }
    // The local half of the combined filter applies to what is shown.
    final visible = [for (final r in controller.items) r.id];
    expect(visible.toSet().length, visible.length, reason: 'duplicate rows');
    final kept = {
      for (final r in controller.sourceItems)
        if (q.tiers.isEmpty || q.tiers.contains(r.tier)) r.id,
    };
    expect(visible.toSet(), kept, reason: 'visible rows');
  }
}

void main() {
  final seeds = int.tryParse(
    const String.fromEnvironment('PAGING_FUZZ_SEEDS', defaultValue: '40'),
  )!;
  for (final mode in _Mode.values) {
    for (final seed in fuzzSeeds(seeds)) {
      test('paging races, ${mode.name}, seed $seed', () async {
        final h = _Harness(seed, mode);
        addTearDown(() {
          h.controller.dispose();
          h.group.close();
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
