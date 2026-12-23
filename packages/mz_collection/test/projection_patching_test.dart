// CollectionProjection's in-place patching: each case is checked against an
// oracle that reads the sections from scratch, and the edits a projection
// reports are replayed to check that they describe the change.
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/src/structure/group_id.dart';
import 'package:test/test.dart';

typedef _R = ({String id, int a, int b, int v});

/// A row whose inner group value may be null (it then stays in its outer
/// section, next to the inner sections).
typedef _S = ({String id, String team, String? size});

_R _row(int i, {int? a, int? b, int v = 0}) =>
    (id: '$i', a: a ?? i % 3, b: b ?? (i ~/ 3) % 2, v: v);

final class _Setup {
  _Setup({bool sorted = false, int count = 24}) {
    group = GroupManager<_R>(
      options: [
        GroupOption<_R, int>(id: 'a', valueBuilder: (r) => r.a),
        GroupOption<_R, int>(id: 'b', valueBuilder: (r) => r.b, order: 1),
      ],
    );
    sort = SortManager<_R>(
      options: [
        if (sorted)
          ValueSortOption<_R, int>(id: 'v', sortIdentifier: (r) => r.v),
      ],
    );
    controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      group: group,
      sort: sort,
    )..addAll([for (var i = 0; i < count; i++) _row(i, v: (i * 7) % 11)]);
  }

  late final GroupManager<_R> group;
  late final SortManager<_R> sort;
  late final CollectionController<_R> controller;

  void dispose() {
    controller.dispose();
    group.close();
    sort.close();
  }
}

/// The positions a projection shows, read from scratch.
List<String> _oracle(CollectionController<_R> controller) {
  final out = <String>[];
  void items(Node<_R> node) {
    for (var i = 0; i < node.length; i++) {
      out.add(node.at(i).id);
    }
  }

  late void Function(Node<_R>) section;
  void content(Node<_R> node) {
    node.children.toList().forEach(section);
    items(node);
  }

  section = (node) {
    out.add('\u0000${node.id}');
    if (!node.isCollapsed) content(node);
  };
  content(controller.root);
  return out;
}

/// Replays a projection's reported edits on the ids it showed before.
final class _Mirror {
  _Mirror(this.projection) : ids = List<String?>.of(projection.slotIds());

  final CollectionProjection<_R> projection;
  List<String?> ids;
  int resets = 0;

  /// Applies the latest edits and checks they lead to what it shows now.
  void follow() {
    for (final change in projection.changes) {
      switch (change) {
        case ProjectionReset():
          resets++;
          ids = List<String?>.of(projection.slotIds());
        case ProjectionInsert(:final index, :final count):
          ids.insertAll(index, List<String?>.filled(count, null));
        case ProjectionRemove(:final index, :final count):
          ids.removeRange(index, index + count);
        case ProjectionUpdate(:final index, :final count):
          ids.fillRange(index, index + count, null);
      }
    }
    final now = projection.slotIds();
    expect(ids.length, now.length, reason: 'replayed length');
    for (var i = 0; i < now.length; i++) {
      if (ids[i] != null) expect(ids[i], now[i], reason: 'replayed slot $i');
    }
    ids = List<String?>.of(now);
  }
}

void main() {
  group('CollectionController', () {
    test('a removal reports the removed key; every report a new serial', () {
      final s = _Setup();
      addTearDown(s.dispose);
      final serials = <int>[];
      final removed = <String?>[];
      s.controller.addChangeListener(() {
        serials.add(s.controller.changeSerial);
        for (final change in s.controller.changes) {
          if (change case CollectionItemRemoved(:final key)) removed.add(key);
        }
      });
      // Not its section's first item: patched in place.
      s.controller
        ..remove('16')
        ..add(_row(99, a: 0, b: 0));
      expect(removed, ['16']);
      expect(serials, hasLength(2));
      expect(serials.last, greaterThan(serials.first));
    });
  });

  group('rebuild', () {
    test('a rebuild asked for mid-change waits for the change', () {
      final s = _Setup();
      addTearDown(s.dispose);
      late CollectionProjection<_R> p;
      s.controller.addChangeListener(() {
        if (s.controller.changes.isNotEmpty) p.rebuild();
      });
      p = CollectionProjection<_R>(controller: s.controller);
      addTearDown(p.dispose);
      var heard = 0;
      p.addChangeListener(() => heard++);
      s.controller.add(_row(70, a: 0, b: 1));
      expect(heard, 1);
      expect(p.changes, [const ProjectionReset()]);
      expect(p.slotIds(), _oracle(s.controller));
    });
  });

  group('catchUp', () {
    // A listener of the controller called before the projection's reads
    // the rows: catchUp applies the change in progress once, and the
    // change's own notification of the projection then does nothing.
    for (final how in ['add', 'addAll', 'replace', 'remove', 'batch']) {
      test('from an earlier listener ($how)', () {
        final s = _Setup();
        addTearDown(s.dispose);
        late CollectionProjection<_R> p;
        var heard = 0;
        List<String>? read;
        s.controller.addChangeListener(() {
          if (s.controller.changes.isEmpty) return;
          final before = heard;
          p.catchUp();
          expect(heard, before + 1);
          read = p.slotIds();
          p.catchUp();
          expect(heard, before + 1);
        });
        p = CollectionProjection<_R>(controller: s.controller)
          ..addChangeListener(() => heard++);
        addTearDown(p.dispose);
        switch (how) {
          case 'add':
            s.controller.add(_row(70, a: 0, b: 1));
          case 'addAll':
            s.controller.addAll([for (var i = 70; i < 120; i++) _row(i)]);
          case 'replace':
            s.controller.replaceAll([for (var i = 0; i < 9; i++) _row(i)]);
          case 'remove':
            s.controller.remove(s.controller.items.first.id);
          default:
            s.controller.batch(() {
              s.controller.add(_row(70));
              s.controller.remove(s.controller.items.first.id);
            });
        }
        expect(heard, 1);
        expect(read, _oracle(s.controller));
        expect(p.slotIds(), _oracle(s.controller));
        // A later change patches the caught-up positions.
        s.controller.add(_row(200, a: 1, b: 0));
        expect(heard, 2);
        expect(p.slotIds(), _oracle(s.controller));
      });
    }

    test('does nothing when the projection has the change, or in a batch', () {
      final s = _Setup();
      addTearDown(s.dispose);
      final p = CollectionProjection<_R>(controller: s.controller);
      addTearDown(p.dispose);
      var heard = 0;
      p.addChangeListener(() => heard++);
      p.catchUp();
      expect(heard, 0);
      s.controller.batch(() {
        s.controller.add(_row(70));
        p.catchUp();
        expect(heard, 0);
      });
      expect(heard, 1);
      expect(p.slotIds(), _oracle(s.controller));
    });
  });

  group('item ordinals', () {
    test('itemOrdinalAt and slotOfItemOrdinal skip headers', () {
      final s = _Setup(count: 40);
      addTearDown(s.dispose);
      final p = CollectionProjection<_R>(
        controller: s.controller,
        loadMore: true,
      );
      addTearDown(p.dispose);
      void check() {
        var ordinal = 0;
        for (var slot = 0; slot < p.totalSlots; slot++) {
          if (p.getItem(slot) == null) {
            expect(p.itemOrdinalAt(slot), -1);
            continue;
          }
          expect(p.itemOrdinalAt(slot), ordinal);
          expect(p.slotOfItemOrdinal(ordinal), slot);
          ordinal++;
        }
        expect(p.itemSlotCount, ordinal);
        expect(p.slotOfItemOrdinal(ordinal), -1);
        expect(p.slotOfItemOrdinal(-1), -1);
        expect(p.itemOrdinalAt(p.totalSlots), -1);
      }

      check();
      s.controller.add(_row(80, a: 2, b: 1));
      check();
      p.collapse(s.controller.root.children.first.id);
      check();
    });
  });

  test('headerIdAt names the section of a header slot only', () {
    final s = _Setup(count: 20);
    addTearDown(s.dispose);
    final p = CollectionProjection<_R>(controller: s.controller);
    addTearDown(p.dispose);
    for (var slot = 0; slot < p.totalSlots; slot++) {
      expect(p.headerIdAt(slot), p.headerAt(slot)?.groupId, reason: '$slot');
    }
    expect(p.headerIdAt(-1), isNull);
    expect(p.headerIdAt(p.totalSlots), isNull);
  });

  test('random edits patch in place', () {
    for (final sorted in [false, true]) {
      final s = _Setup(sorted: sorted, count: 90);
      final random = math.Random(sorted ? 7 : 3);
      final p = CollectionProjection<_R>(controller: s.controller);
      final mirror = _Mirror(p);
      var next = 1000;
      var resets = 0;
      var kept = 0;
      for (var step = 0; step < 400; step++) {
        final shown = p.slotIds();
        final layout = p.layoutVersion;
        final keys = s.controller.sourceItems.map((r) => r.id).toList();
        final key = keys[random.nextInt(keys.length)];
        final op = random.nextInt(6);
        var patched = true;
        switch (op) {
          case 0:
            s.controller.add(
              _row(
                next++,
                a: random.nextInt(3),
                b: random.nextInt(2),
                v: random.nextInt(9),
              ),
            );
          case 1:
            if (keys.length > 20) s.controller.remove(key);
          case 2:
            s.controller.update(key, (r) => (id: r.id, a: r.a, b: r.b, v: r.v));
          case 3:
            s.controller.update(
              key,
              (r) => (id: r.id, a: r.a, b: r.b, v: random.nextInt(9)),
            );
          case 4:
            final sections = [...s.controller.root.descendants().skip(1)];
            final section = sections[random.nextInt(sections.length)];
            p.toggleCollapse(section.id);
          default:
            // Moves the item to another section (a rebuild may follow
            // when it creates or empties one).
            s.controller.update(
              key,
              (r) => (id: r.id, a: random.nextInt(3), b: r.b, v: r.v),
            );
            patched = false;
        }
        final before = mirror.resets;
        mirror.follow();
        if (patched && mirror.resets > before) resets++;
        expect(p.slotIds(), _oracle(s.controller), reason: 'step $step op $op');
        // The layout version holds only while every position shows the
        // row it showed.
        if (p.layoutVersion == layout) {
          kept++;
          expect(p.slotIds(), shown, reason: 'layout kept at step $step');
        }
      }
      // In-place updates (op 2, and op 3 unsorted) keep it.
      expect(kept, greaterThan(40), reason: 'sorted: $sorted');
      // A removal that empties a section, or an add that makes one,
      // re-reads (the controller reports a rebuild): few of those.
      expect(resets, lessThan(12), reason: 'sorted: $sorted');
      p.dispose();
      s.dispose();
    }
  });

  test('a tree keeps its layout version across in-place updates only', () {
    final sort = SortManager<({String id, String? parent, int v})>(
      options: [
        ValueSortOption<({String id, String? parent, int v}), int>(
          id: 'v',
          sortIdentifier: (r) => r.v,
        ),
      ],
    );
    final controller =
        CollectionController<({String id, String? parent, int v})>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          sort: sort,
          initiallyExpanded: true,
        )..addAll([
          for (var i = 0; i < 20; i++)
            (id: '$i', parent: i % 5 == 0 ? null : '${i - i % 5}', v: i),
        ]);
    final p = CollectionProjection<({String id, String? parent, int v})>(
      controller: controller,
    );
    addTearDown(() {
      p.dispose();
      controller.dispose();
      sort.close();
    });
    void expectLayout(void Function() change, {required bool kept}) {
      final shown = p.slotIds();
      final (version, layout) = (p.version, p.layoutVersion);
      change();
      p.totalSlots;
      expect(p.version, isNot(version));
      expect(p.layoutVersion == layout, kept);
      if (kept) expect(p.slotIds(), shown);
    }

    // A root and a leaf change in place.
    expectLayout(
      () => controller.update('5', (r) => (id: r.id, parent: r.parent, v: 5)),
      kept: true,
    );
    expectLayout(
      () => controller.update('7', (r) => (id: r.id, parent: r.parent, v: 7)),
      kept: true,
    );
    // A leaf moves among its siblings, a root among the roots.
    expectLayout(
      () => controller.update('6', (r) => (id: r.id, parent: r.parent, v: 9)),
      kept: false,
    );
    expectLayout(
      () => controller.update('0', (r) => (id: r.id, parent: r.parent, v: 99)),
      kept: false,
    );
    expectLayout(
      () => controller.add((id: '20', parent: '10', v: 0)),
      kept: false,
    );
    expectLayout(() => controller.remove('11'), kept: false);
    expectLayout(
      () => controller.setExpanded('15', expanded: false),
      kept: false,
    );
  });

  group('load-more rows', () {
    test('an item added to a section that shows only subsections and its '
        'load-more row joins the section, before that row', () {
      final group = GroupManager<_S>(
        options: [
          GroupOption<_S, String>(id: 'team', valueBuilder: (r) => r.team),
          GroupOption<_S, String?>(
            id: 'size',
            order: 1,
            valueBuilder: (r) => r.size,
          ),
        ],
      );
      final controller = CollectionController<_S>(
        keyOf: (r) => r.id,
        group: group,
      )..add((id: '1', team: 'a', size: 's'));
      addTearDown(() {
        controller.dispose();
        group.close();
      });
      controller.pagination.setHint('team:a', hasMore: true);
      final p = CollectionProjection<_S>(
        controller: controller,
        loadMore: true,
      );
      addTearDown(p.dispose);
      List<String> rows(CollectionProjection<_S> p) => [
        for (var i = 0; i < p.totalSlots; i++)
          if (p.headerIdAt(i) case final id?)
            'header ${groupKeysOf(id).join('/')}'
          else if (p.loadMoreAt(i) case final id?)
            'more ${groupKeysOf(id).join('/')}'
          else
            p.getItem(i)!.id,
      ];
      expect(rows(p), ['header a', 'header a/s', '1', 'more a']);

      // No size: the item stays in section a, which held no items of its
      // own until now.
      controller.add((id: '2', team: 'a', size: null));
      expect(rows(p), ['header a', 'header a/s', '1', '2', 'more a']);
      final fresh = CollectionProjection<_S>(
        controller: controller,
        loadMore: true,
      );
      addTearDown(fresh.dispose);
      expect(p.slotIds(), fresh.slotIds());
    });
  });
}
