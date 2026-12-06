// Sorted group levels whose sections tie under the group sort: 100k items
// in 100 sections, sorted in runs of ten tied sections (and, to compare,
// without ties), with and without a local item sort. Bulk admission (a
// rebuild), then single edits patched in place: adds and removes, removing
// a section's first item, prepending, moving an item to another section
// and opening a new section
// (with ties, each one moves or creates a section among the sections it
// ties with).
// VM timings, diagnostic only; compare AOT with
//   dart compile exe benchmark/sorted_sections.dart -o /tmp/ss && /tmp/ss
// ignore_for_file: avoid_print

import 'package:mz_collection/mz_collection.dart';

typedef _R = ({String id, int team, int amount});

const _count = 100000;
const _teams = 100;
const _edits = 50;

final List<_R> _items = [
  for (var i = 0; i < _count; i++)
    (id: 'k$i', team: i % _teams, amount: (i * 7919) % _count),
];

// Ten runs of ten tied sections; values from 100 on tie with run value % 100.
int _compareTeams(int a, int b) => ((a % 100) ~/ 10).compareTo((b % 100) ~/ 10);

// Without ties: values from 100 on go after the others.
int _compareDistinct(int a, int b) => a.compareTo(b);

void _run({
  required bool sorted,
  required bool ties,
  required Map<String, List<int>> samples,
}) {
  final group = GroupManager<_R>(
    options: [
      GroupOption<_R, int>(
        id: 'team',
        valueBuilder: (r) => r.team,
        sortOption: SortOption<int, Never>.withComparator(
          id: 'team',
          comparator: ties ? _compareTeams : _compareDistinct,
        ),
      ),
    ],
  );
  final sort = sorted
      ? SortManager<_R>(
          options: [
            ValueSortOption<_R, int>(
              id: 'amount',
              sortIdentifier: (r) => r.amount,
            ),
          ],
        )
      : null;
  final controller = CollectionController<_R>(
    keyOf: (r) => r.id,
    group: group,
    sort: sort,
  );
  void measure(String name, void Function() body) {
    final watch = Stopwatch()..start();
    body();
    (samples[name] ??= []).add(watch.elapsedMicroseconds);
  }

  measure('admit_100k', () => controller.addAll(_items));
  for (var i = 0; i < _edits; i++) {
    measure(
      'add',
      () => controller.add((id: 'n$i', team: i % _teams, amount: i)),
    );
  }
  for (var i = 0; i < _edits; i++) {
    measure('remove', () => controller.remove('n$i'));
  }
  for (var i = 0; i < _edits; i++) {
    measure('remove_first', () => controller.remove('k$i'));
  }
  for (var i = 0; i < _edits; i++) {
    measure(
      'prepend_one',
      () => controller.prependAll([(id: 'p$i', team: i % _teams, amount: i)]),
    );
  }
  for (var i = 0; i < _edits; i++) {
    final key = 'k${200 + i}';
    final amount = controller[key]!.amount;
    measure(
      'move',
      () =>
          controller.upsert((id: key, team: (i + 5) % _teams, amount: amount)),
    );
  }
  for (var i = 0; i < _edits; i++) {
    measure(
      'new_section',
      () => controller.add((id: 'x$i', team: _teams + i, amount: i)),
    );
  }
  controller.dispose();
  group.close();
  sort?.close();
}

void main() {
  for (final (sorted, ties) in [
    (false, true),
    (true, true),
    (false, false),
    (true, false),
  ]) {
    final samples = <String, List<int>>{};
    for (var round = 0; round < 6; round++) {
      // The first round warms up.
      _run(sorted: sorted, ties: ties, samples: round == 0 ? {} : samples);
    }
    print(
      '${sorted ? 'local item sort' : 'no item sort'}, '
      '${ties ? 'tied sections' : 'no ties'}',
    );
    for (final MapEntry(:key, :value) in samples.entries) {
      value.sort();
      print('  $key median ${value[value.length ~/ 2]} us');
    }
  }
}
