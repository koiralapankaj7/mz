// CollectionController.batch: N edits at 100k items, one notification per
// edit (before: no batch) against one per batch (after), with a
// CollectionProjection and a listener that reads it after each
// notification, as a view would.
// VM timings, diagnostic only. Run: dart run benchmark/batch.dart
// ignore_for_file: avoid_print

import 'package:mz_collection/mz_collection.dart';

typedef Row = ({String id, int group, int amount});

void main() {
  const count = 100000;
  final rows = List<Row>.generate(
    count,
    (i) => (id: '$i', group: i % 100, amount: (i * 7919) % count),
  );
  for (final grouped in [false, true]) {
    print(grouped ? 'grouped (100 sections)' : 'flat');
    for (final edits in [100, 1000]) {
      for (final scenario in ['update', 'mixed']) {
        final results = <bool, (int, int, int)>{};
        for (final batched in [false, true]) {
          final samples = <int>[];
          var notifications = 0;
          var resets = 0;
          for (var iteration = 0; iteration < 5; iteration++) {
            final groups = GroupManager<Row>(
              options: [
                if (grouped)
                  GroupOption<Row, int>(id: 'g', valueBuilder: (r) => r.group),
              ],
            );
            final controller = CollectionController<Row>(
              keyOf: (r) => r.id,
              group: groups,
            )..addAll(rows);
            final projection = CollectionProjection<Row>(
              controller: controller,
            );
            var notified = 0;
            var reset = 0;
            var read = 0;
            projection.addChangeListener(() {
              notified++;
              if (projection.changes.any((c) => c is ProjectionReset)) {
                reset++;
              }
              // A view reads what it shows: the slot count and a row.
              read += projection.totalSlots;
              read += projection.indexOfKey('${notified % count}');
            });
            void run() {
              for (var i = 0; i < edits; i++) {
                final key = '${(i * 97) % count}';
                switch (scenario) {
                  case 'update':
                    controller.update(
                      key,
                      (r) => (id: r.id, group: r.group, amount: r.amount + 1),
                    );
                  default:
                    switch (i % 3) {
                      case 0:
                        controller.add((id: 'n$i', group: i % 100, amount: i));
                      case 1:
                        controller.update(
                          key,
                          (r) =>
                              (id: r.id, group: r.group, amount: r.amount + 1),
                        );
                      default:
                        controller.remove(key);
                    }
                }
              }
            }

            final watch = Stopwatch()..start();
            if (batched) {
              controller.batch(run);
            } else {
              run();
            }
            watch.stop();
            if (read == -1) print(read);
            if (iteration >= 1) {
              samples.add(watch.elapsedMicroseconds);
              notifications = notified;
              resets = reset;
            }
            projection.dispose();
            controller.dispose();
            groups.close();
          }
          samples.sort();
          results[batched] = (
            samples[samples.length ~/ 2],
            notifications,
            resets,
          );
        }
        final (before, beforeCount, beforeResets) = results[false]!;
        final (after, afterCount, afterResets) = results[true]!;
        print(
          '  $edits x $scenario: '
          'before ${(before / 1000).toStringAsFixed(1)} ms '
          '($beforeCount notifications, $beforeResets resets), '
          'after ${(after / 1000).toStringAsFixed(1)} ms '
          '($afterCount notification, $afterResets resets)',
        );
      }
    }
  }
}
