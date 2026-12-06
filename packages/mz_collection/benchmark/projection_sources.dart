// Single-change latency of a CollectionProjection at 100k items in 100
// sections: add, in-place update, remove, collapse and expand one section.
// Each median includes the controller's own work and the projection's
// patch (no ProjectionReset is allowed), with each section's lazy key
// indexes built (a section's first keyed read after a load builds them
// once, O(section), not measured here).
// VM timings, diagnostic only. Run: dart run benchmark/projection_sources.dart
// ignore_for_file: avoid_print

import 'package:mz_collection/mz_collection.dart';

typedef Row = ({String id, int group, int amount});

void main() {
  const count = 100000;
  final rows = List<Row>.generate(
    count,
    (i) => (id: '$i', group: i % 100, amount: i),
  );
  {
    final samples = <String, List<int>>{};
    for (var iteration = 0; iteration < 13; iteration++) {
      final groups = GroupManager<Row>(
        options: [GroupOption<Row, int>(id: 'g', valueBuilder: (r) => r.group)],
      );
      final controller = CollectionController<Row>(
        keyOf: (r) => r.id,
        group: groups,
      )..addAll(rows);
      final projection = CollectionProjection<Row>(controller: controller);
      final sections = controller.root.children.toList();
      // Steady state: each section's lazy key and position indexes are
      // built (by the first reads after a load; this is not measured).
      for (final section in sections) {
        section
          ..containsKey(section.at(0).id)
          ..indexOfKey(section.at(0).id);
      }
      void measure(String name, void Function() body) {
        final watch = Stopwatch()..start();
        body();
        watch.stop();
        if (projection.changes.contains(const ProjectionReset())) {
          throw StateError('$name re-read everything');
        }
        if (iteration >= 3) {
          (samples[name] ??= []).add(watch.elapsedMicroseconds);
        }
      }

      for (var i = 0; i < 20; i++) {
        final key = '${1000 + i * 7}';
        measure(
          'add',
          () => controller.add((id: 'n$i', group: i * 3 % 100, amount: -i)),
        );
        measure(
          'update_in_place',
          () => controller.update(
            key,
            (r) => (id: r.id, group: r.group, amount: r.amount),
          ),
        );
        measure('remove', () => controller.remove('n$i'));
        final section = sections[i * 5 % sections.length].id;
        measure('collapse_section', () => projection.collapse(section));
        measure('expand_section', () => projection.expand(section));
      }
      if (projection.totalSlots < count * 0.98) throw StateError('lost rows');
      projection.dispose();
      controller.dispose();
      groups.close();
    }
    print('no sources');
    for (final MapEntry(:key, :value) in samples.entries) {
      value.sort();
      print('  $key median ${value[value.length ~/ 2]} us');
    }
  }
}
