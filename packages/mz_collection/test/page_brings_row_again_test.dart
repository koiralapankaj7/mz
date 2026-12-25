// Rows that a page brings again, because the data of the server moved between
// two pages: the newest version is shown, once, where the row stood.
import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Row = ({String id, String? parent, int version});

void main() {
  test('the next page brings a newer version of a row', () async {
    final controller = CollectionController<_Row>(
      keyOf: (row) => row.id,
      dataLoader: (request) async => request.token.isEmpty
          ? const PageResponse(
              items: [
                (id: 'a', parent: null, version: 1),
                (id: 'b', parent: null, version: 1),
              ],
              nextToken: OffsetToken(2),
            )
          : const PageResponse(
              items: [
                (id: 'a', parent: null, version: 2),
                (id: 'c', parent: null, version: 1),
              ],
              nextToken: PageToken.end,
            ),
    );
    addTearDown(controller.dispose);
    await controller.load();
    await controller.load();
    expect(
      [for (final row in controller.items) '${row.id}${row.version}'],
      ['a2', 'b1', 'c1'],
    );
  });

  for (final seed in fuzzSeeds(40)) {
    test('each row is shown once, as it came last, seed $seed', () async {
      final random = Random(seed);
      var made = 0;
      _Row make(String? parent) =>
          (id: 'r${made++}', parent: parent, version: 0);
      final server = <String?, List<_Row>>{
        null: [for (var i = 0; i < 12; i++) make(null)],
      };
      for (final parent in ['r0', 'r1']) {
        server[parent] = [for (var i = 0; i < 6; i++) make(parent)];
      }

      final cameLast = <String, int>{};
      final controller = CollectionController<_Row>(
        keyOf: (row) => row.id,
        parentKeyOf: (row) => row.parent,
        defaultPageSize: 3,
        dataLoader: (request) async {
          final rows = server[request.extra?['nodeId']]!;
          final from = switch (request.token) {
            OffsetToken(:final offset) => min(offset, rows.length),
            _ => 0,
          };
          final to = min(from + request.limit, rows.length);
          final items = rows.sublist(from, to);
          for (final row in items) {
            cameLast[row.id] = row.version;
          }
          return PageResponse(
            items: items,
            nextToken: to == rows.length ? PageToken.end : OffsetToken(to),
            childHints: const {'r0': true, 'r1': true},
          );
        },
      );
      addTearDown(controller.dispose);

      for (var step = 0; step < 30; step++) {
        final rows = server.values.elementAt(random.nextInt(server.length));
        switch (random.nextInt(5)) {
          case 0 || 1:
            // Those after the new one are met again at the next offset.
            rows.insert(0, make(rows.first.parent));
            for (final (at, (:id, :parent, :version))
                in rows.indexed.toList()) {
              if (random.nextBool()) continue;
              rows[at] = (id: id, parent: parent, version: version + 1);
            }
          case 2 || 3:
            await controller.load();
          default:
            await controller.loadChildren('r${random.nextInt(2)}');
        }
        expect(
          {for (final row in controller.sourceItems) row.id: row.version},
          cameLast,
          reason: 'seed $seed, step $step',
        );
        expect(controller.sourceItems, hasLength(cameLast.length));
      }
    });
  }
}
