// How many items a section has where they come from: declared with the section,
// and shown while not all of them are loaded.

import 'dart:async';
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/src/utils/list_utils.dart'
    show debugScannedElements;
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _R = ({String id, String team, String? size});

_R _r(String id, String team, [String? size]) =>
    (id: id, team: team, size: size);

String _stateId(String groupId) => PaginationEdge.node(groupId).id;

/// A collection grouped by team and size, whose section pages come when the
/// test says so.
final class _Server {
  _Server() {
    controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      group: group,
      filter: filter,
      dataLoader: (request) => (_asked = Completer()).future,
    );
    projection = CollectionProjection<_R>(controller: controller);
    addTearDown(() {
      projection.dispose();
      controller.dispose();
      group.close();
      filter.close();
    });
  }

  final group = GroupManager<_R>(
    options: [
      GroupOption<_R, String>(id: 'team', valueBuilder: (r) => r.team),
      GroupOption<_R, String?>(
        id: 'size',
        order: 1,
        valueBuilder: (r) => r.size,
      ),
    ],
  );
  final filter = FilterManager<_R>(
    filters: [Filter<_R, String>(id: 'hide', test: (r, v) => r.id != v)],
  );
  late final CollectionController<_R> controller;
  late final CollectionProjection<_R> projection;
  late Completer<PageResponse<_R>> _asked;

  PaginationState get pagination => controller.pagination;

  /// Asks for a page of the section [path], which has more unless something
  /// said otherwise.
  void ask(List<String> path) {
    final id = controller.groupIdFor(path);
    if (pagination.getHint(_stateId(id)) == null) {
      pagination.setHint(_stateId(id), hasMore: true);
    }
    unawaited(controller.loadChildren(id).catchError((_) {}));
  }

  Future<void> answer(List<_R> items, {bool more = false}) {
    _asked.complete(
      PageResponse(
        items: items,
        nextToken: more ? const PageToken.cursor('next') : PageToken.end,
      ),
    );
    return Future<void>.delayed(Duration.zero);
  }

  Future<void> fail() {
    _asked.completeError(StateError('offline'));
    return Future<void>.delayed(Duration.zero);
  }

  /// The headers from top to bottom, each with its count.
  String get counts => [
    for (var i = 0; i < projection.totalSlots; i++)
      if (projection.headerAt(i) case final header?)
        '${header.label} ${header.totalCount}',
  ].join(', ');
}

void main() {
  late _Server server;
  late CollectionController<_R> controller;

  setUp(() {
    server = _Server();
    controller = server.controller;
  });

  test('a section counts what was declared until its last page', () async {
    controller.declareSection(['a'], totalCount: 7);
    expect(server.counts, 'a 7');
    server.ask(['a']);
    await server.answer([_r('1', 'a'), _r('2', 'a')], more: true);
    expect(server.counts, 'a 7');
    expect(server.projection.headerAt(0)!.itemCount, 2);
    controller.add(_r('own', 'a'));
    expect(server.counts, 'a 7');
    server.ask(['a']);
    await server.fail();
    expect(server.counts, 'a 7');
    server.ask(['a']);
    await server.answer([_r('3', 'a')]);
    expect(server.counts, 'a 4');
    controller.remove('1');
    expect(server.counts, 'a 3');
  });

  test('a section never counts less than are there', () {
    controller
      ..declareSection(['a'], totalCount: 1)
      ..addAll([_r('1', 'a'), _r('2', 'a')]);
    expect(server.counts, 'a 2');
  });

  test('a hint that there is no more says that all are loaded', () {
    controller
      ..declareSection(['a'], totalCount: 7)
      ..add(_r('1', 'a'));
    expect(server.counts, 'a 7');
    server.pagination.setHint(
      _stateId(controller.groupIdFor(['a'])),
      hasMore: false,
    );
    expect(server.counts, 'a 1');
  });

  test('a loaded section still counts its items while all is refreshed', () {
    return Future(() async {
      controller.declareSections([
        const SectionDeclaration(['a'], totalCount: 3),
        const SectionDeclaration(['b'], totalCount: 9),
      ]);
      server.ask(['a']);
      await server.answer([_r('1', 'a'), _r('2', 'a'), _r('3', 'a')]);
      controller.remove('1');
      expect(server.counts, 'a 2, b 9');
      unawaited(controller.refresh().catchError((_) {}));
      expect(server.counts, 'a 2, b 9');
      await server.fail();
      expect(server.counts, 'a 2, b 9');
    });
  });

  test('a loaded section counts anew once a refresh took its items', () async {
    controller.declareSection(['a'], totalCount: 3);
    server.ask(['a']);
    await server.answer([_r('1', 'a'), _r('2', 'a'), _r('3', 'a')]);
    unawaited(controller.refresh());
    await server.answer([]);
    expect(server.counts, 'a 3');
    unawaited(controller.loadChildren(controller.groupIdFor(['a'])));
    expect(server.counts, 'a 3');
    await server.answer([_r('1', 'a')], more: true);
    expect(server.counts, 'a 3');
    server.ask(['a']);
    await server.answer([]);
    expect(server.counts, 'a 1');
  });

  test('a section above others adds up what they count', () async {
    controller.declareSections([
      const SectionDeclaration(['a', 's'], totalCount: 7),
      const SectionDeclaration(['a', 'm'], totalCount: 5),
    ]);
    expect(server.counts, 'a 12, s 7, m 5');
    controller.addAll([_r('1', 'a', 'l'), _r('2', 'a')]);
    expect(server.counts, 'a 14, s 7, m 5, l 1');
    server.ask(['a', 's']);
    await server.answer([_r('3', 'a', 's')]);
    expect(server.counts, 'a 8, s 1, m 5, l 1');
  });

  test('its own count is for when one of them has none', () async {
    controller.declareSections([
      const SectionDeclaration(['a'], totalCount: 20),
      const SectionDeclaration(['a', 's'], totalCount: 7),
      const SectionDeclaration(['a', 'm']),
    ]);
    server.pagination.setHints({
      _stateId(controller.groupIdFor(['a'])): false,
      _stateId(controller.groupIdFor(['a', 'm'])): true,
    });
    expect(server.counts, 'a 20, s 7, m 0');
    server.ask(['a', 'm']);
    await server.answer([_r('1', 'a', 'm')]);
    expect(server.counts, 'a 8, s 7, m 1');
  });

  test('a filter counts the loaded items that it lets through', () {
    controller
      ..declareSection(['a'], totalCount: 7)
      ..addAll([_r('1', 'a'), _r('2', 'a')]);
    server.filter['hide']!.add('1');
    expect(server.counts, 'a 1');
    server.filter['hide']!.clear();
    expect(server.counts, 'a 7');
  });

  test('declared again, a section takes the new count in its place', () {
    controller.declareSections([
      const SectionDeclaration(['a'], totalCount: 7),
      const SectionDeclaration(['b'], totalCount: 5),
    ]);
    expect(controller.declareSection(['a'], totalCount: 8), isFalse);
    expect(server.counts, 'a 8, b 5');
    controller
      ..add(_r('1', 'a'))
      ..declareSection(['a']);
    expect(server.counts, 'a 1, b 5');
    controller.undeclareSection(['b']);
    expect(server.counts, 'a 1');
  });

  test('a count is for the section that all values name', () {
    controller.declareSections([
      const SectionDeclaration(['a', null], totalCount: 7),
      const SectionDeclaration(['a', 's', 'extra'], totalCount: 5),
    ]);
    expect(server.counts, 'a 0, s 0');
  });

  test('counts are added up once, not whenever a header is read', () {
    int reads(int sections) {
      final server = _Server();
      server.controller
        ..declareSections([
          for (var i = 0; i < sections; i++)
            SectionDeclaration(['a', '$i'], totalCount: 2),
        ])
        ..add(_r('1', 'a', '0'));
      expect(server.projection.headerAt(0)!.totalCount, 2 * sections);
      final before = debugScannedElements;
      for (var frame = 0; frame < 10; frame++) {
        server.controller.update('1', (r) => _r(r.id, r.team, r.size));
        for (var i = 0; i < 20; i++) {
          server.projection.headerAt(i);
        }
      }
      return debugScannedElements - before;
    }

    expect(reads(1000), reads(20));
  });

  test('collections without declared counts add nothing up', () {
    controller
      ..declareSection(['a', 's'])
      ..addAll([_r('1', 'a', 's'), _r('2', 'b', 's')]);
    final before = debugScannedElements;
    expect(server.counts, 'a 1, s 1, b 1, s 1');
    expect(debugScannedElements, before);
  });

  // The rule itself, against a model of what the server and the user did.
  test('counts follow what is loaded (random)', () async {
    for (final seed in fuzzSeeds(60)) {
      await _countsFuzz(seed);
    }
  });
}

/// What is known of a section with items of its own.
final class _Section {
  _Section(this.path);

  final List<String> path;
  int? declared;
  bool isDeclared = false;

  /// Whether its last page has come.
  bool isLoaded = false;
  final items = <String>[];

  /// What it counts, and whether that is everything.
  (int, bool) count(String? hidden) => switch (declared) {
    _ when hidden != null => (items.where((id) => id != hidden).length, true),
    final declared? when !isLoaded => (math.max(declared, items.length), true),
    _ => (items.length, isLoaded || !isDeclared),
  };
}

Future<void> _countsFuzz(int seed) async {
  final random = math.Random(seed);
  final server = _Server();
  final controller = server.controller;
  final teams = <String, (int?, Map<String, _Section>)>{};
  final declared = <SectionDeclaration>[];
  for (final team in ['a', 'b', 'c'].take(1 + random.nextInt(3))) {
    int? count() => random.nextInt(3) == 0 ? null : random.nextInt(12);
    final sections = {
      for (final size in ['s', 'm', 'l'])
        size: _Section([team, size])
          ..isDeclared = random.nextInt(4) > 0
          ..declared = count(),
    };
    final own = count();
    teams[team] = (own, sections);
    declared.add(SectionDeclaration([team], totalCount: own));
    for (final section in sections.values) {
      if (!section.isDeclared) {
        section.declared = null;
        continue;
      }
      declared.add(
        SectionDeclaration(section.path, totalCount: section.declared),
      );
    }
  }
  controller.declareSections(declared);
  server.pagination.setHints({
    for (final SectionDeclaration(:values) in declared)
      _stateId(controller.groupIdFor(values)): values.length == 2,
  });
  var next = 0;
  String? hidden;
  final all = [for (final (_, sections) in teams.values) ...sections.values];

  for (var step = 0; step < 40; step++) {
    final section = all[random.nextInt(all.length)];
    final [team, size] = section.path;
    final op = random.nextInt(7);
    switch (op) {
      case 0 || 1 || 2 when section.isDeclared && !section.isLoaded:
        server.ask(section.path);
        if (random.nextInt(4) == 0) {
          await server.fail();
          break;
        }
        final page = [
          for (var i = random.nextInt(4); i > 0; i--)
            _r('${next++}', team, size),
        ];
        final more = random.nextInt(3) > 0;
        await server.answer(page, more: more);
        section
          ..items.addAll([for (final r in page) r.id])
          ..isLoaded = !more;
      case 3:
        final item = _r('${next++}', team, size);
        controller.add(item);
        section.items.add(item.id);
      case 4 when section.items.isNotEmpty:
        final id = section.items.removeAt(random.nextInt(section.items.length));
        controller.remove(id);
      case 5 when section.isDeclared:
        section.declared = random.nextInt(12);
        controller.declareSection(section.path, totalCount: section.declared);
      case 6:
        server.filter['hide']!.clear();
        hidden = random.nextBool() ? '${random.nextInt(next + 1)}' : null;
        if (hidden != null) server.filter['hide']!.add(hidden);
    }
    final expected = <String>[];
    teams.forEach((team, known) {
      final (own, sections) = known;
      final counts = [for (final s in sections.values) s.count(hidden)];
      final sum = counts.fold(0, (sum, count) => sum + count.$1);
      final isAll = counts.every((count) => count.$2);
      expected.add(
        '$team ${isAll || own == null ? sum : math.max(own, sum)}',
      );
    });
    final actual = [
      for (var i = 0; i < server.projection.totalSlots; i++)
        if (server.projection.headerAt(i) case final header?
            when header.depth == 0)
          '${header.label} ${header.totalCount}',
    ];
    expect(actual, expected, reason: 'seed $seed, step $step, op $op');
    for (final section in all) {
      final node = controller.root.findNode(
        controller.groupIdFor(section.path),
      );
      final (count, _) = section.count(hidden);
      expect(
        node == null ? 0 : controller.totalCountOf(node),
        count,
        reason: 'seed $seed, step $step, op $op, section ${section.path}',
      );
    }
  }
}
