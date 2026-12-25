// Group sections whose rows come from their own pages only (the top-level
// pages name the sections) never show the rows of two queries together,
// whatever loads, fails or answers late.
import 'dart:async';
import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Row = ({String id, String team, int query});

const _teams = ['a', 'b'];
const _pageSize = 2;
const _rowsOfTeam = 5;

String _sectionOf(String team) => 'team:$team';

/// Answers the requests in the order that the test asks for, each with the
/// rows of the query it was sent for.
class _Server {
  int query = 0;
  final _waiting = <void Function({required bool fails})>[];

  bool get isIdle => _waiting.isEmpty;
  int get waiting => _waiting.length;

  Future<PageResponse<_Row>> load(PageRequest request) {
    final completer = Completer<PageResponse<_Row>>();
    final asked = query;
    _waiting.add(({required fails}) {
      if (fails) {
        completer.completeError(StateError('down'));
      } else {
        completer.complete(_answer(request, asked));
      }
    });
    return completer.future;
  }

  PageResponse<_Row> _answer(PageRequest request, int query) {
    final section = request.extra?['nodeId'];
    if (section == null) {
      return PageResponse(
        items: const [],
        nextToken: PageToken.end,
        childHints: {for (final team in _teams) _sectionOf(team): true},
      );
    }
    final team = _teams.firstWhere((team) => _sectionOf(team) == section);
    final from = switch (request.token) {
      OffsetToken(:final offset) => offset,
      _ => 0,
    };
    final end = min(from + request.limit, _rowsOfTeam);
    return PageResponse(
      items: [
        for (var i = from; i < end; i++)
          (id: '$team${query * 10 + i}', team: team, query: query),
      ],
      nextToken: end == _rowsOfTeam ? PageToken.end : OffsetToken(end),
    );
  }

  Future<void> answer(int at, {bool fails = false}) async {
    _waiting.removeAt(at)(fails: fails);
    await _settle();
  }
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

CollectionController<_Row> _controller(_Server server) {
  final group = GroupManager<_Row>(
    options: [
      GroupOption<_Row, String>(id: 'team', valueBuilder: (row) => row.team),
    ],
  );
  final controller = CollectionController<_Row>(
    keyOf: (row) => row.id,
    group: group,
    dataLoader: server.load,
    defaultPageSize: _pageSize,
  );
  addTearDown(() {
    controller.dispose();
    group.close();
  });
  return controller;
}

List<String> _ids(CollectionController<_Row> controller) => [
  for (final row in controller.sourceItems) row.id,
];

void main() {
  late _Server server;
  late CollectionController<_Row> controller;

  setUp(() async {
    server = _Server();
    controller = _controller(server);
    unawaited(controller.load());
    await server.answer(0);
  });

  test('the next page of a section replaces its rows after a refresh '
      'that failed', () async {
    for (final team in _teams) {
      unawaited(controller.loadChildren(_sectionOf(team)));
      await server.answer(0);
    }
    expect(_ids(controller), ['a0', 'a1', 'b0', 'b1']);
    server.query = 1;
    controller.refresh().ignore();
    await server.answer(0, fails: true);
    expect(_ids(controller), ['a0', 'a1', 'b0', 'b1']);

    unawaited(controller.loadChildren(_sectionOf('a')));
    await server.answer(0);
    expect(_ids(controller), ['a10', 'a11', 'b0', 'b1']);
    unawaited(controller.loadChildren(_sectionOf('a')));
    await server.answer(0);
    expect(_ids(controller), ['a10', 'a11', 'b0', 'b1', 'a12', 'a13']);
  });

  test('a page of a section that comes before the refresh replaces its '
      'rows', () async {
    unawaited(controller.loadChildren(_sectionOf('a')));
    await server.answer(0);
    server.query = 1;
    controller.refresh().ignore();
    unawaited(controller.loadChildren(_sectionOf('a')));
    await server.answer(1);
    expect(_ids(controller), ['a10', 'a11']);
  });

  test('a page of a section continues after the rows that the app gave it, '
      'also after a refresh that failed', () async {
    controller.addAll([(id: 'given', team: 'a', query: 0)]);
    unawaited(controller.loadChildren(_sectionOf('a')));
    await server.answer(0);
    controller.refresh().ignore();
    await server.answer(0, fails: true);
    unawaited(controller.loadChildren(_sectionOf('a')));
    await server.answer(0);
    expect(_ids(controller), ['given', 'a0', 'a1']);
  });

  test('the sections of a section that is replaced load from their first '
      'page again', () async {
    final tokens = <PageToken>[];
    final group = GroupManager<_Row>(
      options: [
        GroupOption<_Row, String>(id: 'team', valueBuilder: (row) => row.team),
        GroupOption<_Row, int>(id: 'query', valueBuilder: (row) => row.query),
      ],
    );
    final nested = CollectionController<_Row>(
      keyOf: (row) => row.id,
      group: group,
      dataLoader: (request) async {
        if (request.extra?['nodeId'] == 'team:a/query:0') {
          tokens.add(request.token);
          return PageResponse(
            items: [(id: 'inner${tokens.length}', team: 'a', query: 0)],
            nextToken: OffsetToken(tokens.length),
          );
        }
        return const PageResponse(
          items: [(id: 'outer', team: 'a', query: 1)],
          nextToken: PageToken.end,
          application: PageApplication.replace,
        );
      },
    );
    addTearDown(() {
      nested.dispose();
      group.close();
    });
    nested.pagination
      ..setHint('team:a', hasMore: true)
      ..setHint('team:a/query:0', hasMore: true);
    await nested.loadChildren('team:a/query:0');
    expect(_ids(nested), ['inner1']);
    await nested.loadChildren('team:a');
    expect(_ids(nested), ['outer']);
    await nested.loadChildren('team:a/query:0');
    expect(tokens, [PageToken.empty, PageToken.empty]);
  });

  for (final seed in fuzzSeeds(60)) {
    test('a section shows the rows of one query, seed $seed', () async {
      final random = Random(seed);
      final steps = <String>[];
      for (var step = 0; step < 40; step++) {
        switch (random.nextInt(6)) {
          case 0:
            server.query++;
            controller.refresh().ignore();
            steps.add('query ${server.query}');
          case 1 || 2:
            final team = _teams[random.nextInt(_teams.length)];
            controller.loadChildren(_sectionOf(team)).ignore();
            steps.add('load $team');
          default:
            if (server.isIdle) continue;
            final at = random.nextInt(server.waiting);
            final fails = random.nextInt(3) == 0;
            steps.add('answer $at${fails ? ' with an error' : ''}');
            await server.answer(at, fails: fails);
        }
        for (final team in _teams) {
          expect(
            {
              for (final row in controller.sourceItems)
                if (row.team == team) row.query,
            },
            hasLength(lessThan(2)),
            reason: 'seed $seed: $steps, ${_ids(controller)}',
          );
        }
      }

      while (!server.isIdle) {
        await server.answer(0);
      }
      controller.refresh().ignore();
      await server.answer(0);
      for (var page = 0; page < _rowsOfTeam; page++) {
        for (final team in _teams) {
          controller.loadChildren(_sectionOf(team)).ignore();
          if (!server.isIdle) await server.answer(0);
        }
      }
      expect(_ids(controller).toSet(), {
        for (final team in _teams)
          for (var i = 0; i < _rowsOfTeam; i++) '$team${server.query * 10 + i}',
      }, reason: 'seed $seed: $steps');
    });
  }
}
