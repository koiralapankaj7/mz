// A sort change re-sorts the items of each section in place (no regroup).
import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _T = ({String id, String team, int? points});

void main() {
  for (final size in [6, 1500]) {
    test('sorting keeps the sections and orders within them ($size)', () {
      var grouped = 0;
      final rows = [
        for (var i = 0; i < size; i++)
          (id: 't$i', team: i.isEven ? 'A' : 'B', points: (i * 7) % 5),
      ];
      final sort = SortManager<_T>();
      final group = GroupManager<_T>(
        options: [
          GroupOption<_T, String>(
            id: 'team',
            valueBuilder: (r) {
              grouped++;
              return r.team;
            },
          ),
        ],
      );
      final controller = CollectionController<_T>(
        keyOf: (r) => r.id,
        sort: sort,
        group: group,
      )..addAll(rows);
      addTearDown(controller.dispose);
      final sectionA = controller.root.child('team:A')!;
      final before = grouped;

      sort.setCurrent(
        ValueSortOption<_T, int>(id: 'points', sortIdentifier: (r) => r.points),
      );

      expect(grouped, before, reason: 'no regroup');
      expect(identical(controller.root.child('team:A'), sectionA), isTrue);
      List<_T> expected(String team) =>
          [...rows.where((r) => r.team == team)]..sort((a, b) {
            final byPoints = a.points!.compareTo(b.points!);
            return byPoints != 0
                ? byPoints
                : int.parse(a.id.substring(1)) - int.parse(b.id.substring(1));
          });
      expect([...sectionA], expected('A'));
      expect([...controller.root.child('team:B')!], expected('B'));

      // Later patches still find sorted positions.
      controller.add((id: 'new', team: 'A', points: 0));
      final points = [
        for (final r in controller.root.child('team:A')!) r.points!,
      ];
      expect(points, [...points]..sort());
      expect(
        controller.root.child('team:A')!.contains((
          id: 'new',
          team: 'A',
          points: 0,
        )),
        isTrue,
      );
    });
  }

  test('a regroup after appends, prepends and updates keeps the sort', () {
    // Few items at once are merged into the kept sorted list by binary
    // search; a regroup reuses that list instead of sorting again.
    final rows = [
      for (var i = 0; i < 400; i++)
        (id: 't$i', team: i.isEven ? 'A' : 'B', points: (i * 7) % 5),
    ];
    final sort = SortManager<_T>();
    final group = GroupManager<_T>();
    final controller = CollectionController<_T>(
      keyOf: (r) => r.id,
      sort: sort,
      group: group,
    )..addAll(rows);
    addTearDown(controller.dispose);
    sort.setCurrent(
      ValueSortOption<_T, int>(id: 'points', sortIdentifier: (r) => r.points),
    );
    // Ties with every existing points value, and the ends.
    final appended = [
      (id: 'a0', team: 'A', points: 2),
      (id: 'a1', team: 'B', points: 2),
      (id: 'a2', team: 'A', points: 4),
    ];
    controller
      ..addAll(appended)
      ..add((id: 'a3', team: 'B', points: 0));
    final prepended = [
      (id: 'p0', team: 'B', points: 2),
      (id: 'p1', team: 'A', points: 0),
    ];
    controller
      ..prependAll(prepended)
      ..update('t5', (r) => (id: r.id, team: r.team, points: 3));
    group.setAll([
      GroupOption<_T, String>(id: 'team', valueBuilder: (r) => r.team),
    ]);

    // Source order: prepended, rows (t5 updated in place), appended.
    final source = [
      ...prepended,
      for (final r in rows)
        if (r.id == 't5') (id: 't5', team: r.team, points: 3) else r,
      ...appended,
      (id: 'a3', team: 'B', points: 0),
    ];
    List<String> expected(String team) {
      final order =
          [
            for (var i = 0; i < source.length; i++)
              if (source[i].team == team) i,
          ]..sort((x, y) {
            final byPoints = source[x].points.compareTo(source[y].points);
            return byPoints != 0 ? byPoints : x - y;
          });
      return [for (final i in order) source[i].id];
    }

    expect([
      for (final r in controller.root.child('team:A')!) r.id,
    ], expected('A'));
    expect([
      for (final r in controller.root.child('team:B')!) r.id,
    ], expected('B'));
  });
}
