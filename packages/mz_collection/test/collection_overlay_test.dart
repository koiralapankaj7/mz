import 'dart:async';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _Row = ({String id, String title, String group});

_Row _row(String id, [String title = 'given']) =>
    (id: id, title: title, group: 'g');

/// Shows other titles for some rows and hides others.
class _Overlay implements CollectionOverlay<_Row> {
  final titles = <String, String>{};
  final hidden = <String>{};

  /// What it was told, in order.
  final log = <String>[];

  @override
  bool isEmpty = false;

  @override
  Map<String, _Row> lay(Map<String, _Row> items, {required bool replaces}) {
    log.add(
      '${replaces ? 'all' : 'lay'} '
      '${items.values.map((row) => '${row.id}:${row.title}').join(' ')}',
    );
    return {
      for (final MapEntry(:key, value: row) in items.entries)
        if (!hidden.contains(key))
          key: (id: key, title: titles[key] ?? row.title, group: row.group),
    };
  }

  @override
  void removed(Iterable<String> keys) => log.add('removed ${keys.join(' ')}');

  @override
  void Function(void Function() store) startLoad() {
    log.add('start');
    return (store) {
      log.add('land');
      store();
      log.add('end');
    };
  }
}

void main() {
  late _Overlay overlay;
  late CollectionController<_Row> rows;

  CollectionController<_Row> controller({
    DataLoader<_Row>? dataLoader,
    GroupManager<_Row>? group,
  }) {
    overlay = _Overlay();
    final rows = CollectionController<_Row>(
      keyOf: (row) => row.id,
      dataLoader: dataLoader,
      group: group,
      overlay: overlay,
    );
    addTearDown(rows.dispose);
    return rows;
  }

  List<String> shown() => [
    for (final row in rows.sourceItems) '${row.id}:${row.title}',
  ];

  group('lays its values once over what is given', () {
    final entries = <String, (void Function(), String, List<String>)>{
      'add': (() => rows.add(_row('c')), 'lay c:given', ['a:a', 'b:b', 'c:C']),
      'addAll': (
        () => rows.addAll([_row('a'), _row('c')]),
        'lay c:given',
        ['a:a', 'b:b', 'c:C'],
      ),
      'prependAll': (
        () => rows.prependAll([_row('a'), _row('c')]),
        'lay c:given',
        ['c:C', 'a:a', 'b:b'],
      ),
      'insert': (
        () => rows.insert(1, _row('c')),
        'lay c:given',
        ['a:a', 'c:C', 'b:b'],
      ),
      'upsert': (
        () => rows.upsert(_row('b')),
        'lay b:given',
        ['a:a', 'b:B'],
      ),
      'upsertAll': (
        () => rows.upsertAll([_row('b'), _row('c')]),
        'lay b:given c:given',
        ['a:a', 'b:B', 'c:C'],
      ),
      'update': (
        () => rows.update('b', (row) => _row('b')),
        'lay b:given',
        ['a:a', 'b:B'],
      ),
      'applyDiff': (
        () => rows.applyDiff(upserts: [_row('b'), _row('c')]),
        'lay b:given c:given',
        ['a:a', 'b:B', 'c:C'],
      ),
      'replaceAll': (
        () => rows.replaceAll([_row('b'), _row('a')]),
        'all b:given a:given',
        ['b:B', 'a:given'],
      ),
      'flushUpdates': (
        () => rows
          ..queueUpdate(_row('b'))
          ..flushUpdates(),
        'lay b:given',
        ['a:a', 'b:B'],
      ),
    };
    for (final MapEntry(key: name, value: (give, told, after))
        in entries.entries) {
      test(name, () {
        rows = controller()..addAll([_row('a', 'a'), _row('b', 'b')]);
        overlay
          ..titles.addAll({'b': 'B', 'c': 'C'})
          ..log.clear();
        give();
        expect(overlay.log.where((line) => !line.startsWith('removed ')), [
          told,
        ]);
        expect(shown(), after);
      });
    }

    test('insertInSection', () {
      rows = controller(
        group: GroupManager(
          options: [GroupOption(id: 'g', valueBuilder: (row) => row.group)],
        ),
      )..addAll([_row('a', 'a'), _row('b', 'b')]);
      final section = rows.groupIdFor(['g']);
      overlay
        ..titles.addAll({'c': 'C', 'd': 'D'})
        ..log.clear();
      rows
        ..insertInSection(section, 1, _row('c'))
        ..insertInSection(section, 3, _row('d'));
      expect(overlay.log, ['lay c:given', 'lay d:given']);
      expect(shown(), ['a:a', 'c:C', 'b:b', 'd:D']);
    });
  });

  test('it is not asked while it is empty', () {
    rows = controller();
    overlay.isEmpty = true;
    rows
      ..add(_row('a'))
      ..update('a', (row) => _row('a', 'b'))
      ..replaceAll([_row('b')])
      ..clear();
    expect(overlay.log, isEmpty);
  });

  test('what it hides is not stored', () {
    rows = controller();
    overlay.hidden.add('x');
    expect(rows.add(_row('x')), isFalse);
    expect(rows.insert(0, _row('x')), isFalse);
    expect(rows.upsert(_row('x')), isFalse);
    expect(rows.addAll([_row('x'), _row('a')]), 1);
    expect(rows.upsertAll([_row('x'), _row('b')]), 1);
    rows.applyDiff(upserts: [_row('x')]);
    expect(shown(), ['a:given', 'b:given']);
    rows.replaceAll([_row('x'), _row('b')]);
    expect(shown(), ['b:given']);
  });

  test('setTree does not ask about the items that stay', () {
    rows = controller()..addAll([_row('a'), _row('b')]);
    overlay
      ..log.clear()
      ..hidden.add('d');
    rows.setTree((_) => null);
    expect(overlay.log, isEmpty);

    rows.setTree(
      (_) => null,
      items: [_row('c'), rows['b']!, _row('d'), rows['a']!],
    );
    expect(overlay.log, ['lay c:given d:given']);
    expect([for (final row in rows.sourceItems) row.id], ['c', 'b', 'a']);
  });

  test('it is told what is removed, and not what is only missing', () {
    rows = controller()
      ..addAll([for (final id in 'abcdef'.split('')) _row(id)]);
    overlay.log.clear();
    rows
      ..remove('a')
      ..remove('hidden')
      ..removeAll(['b', 'other'])
      ..removeWhere((row) => row.id == 'c')
      ..applyDiff(removals: ['d']);
    expect(overlay.log, [
      'removed a',
      'removed hidden',
      'removed b other',
      'removed c',
      'removed d',
    ]);
    overlay.log.clear();
    rows
      ..replaceAll([_row('e')])
      ..clear();
    expect(overlay.log, ['all e:given', 'all ']);
    expect(rows.sourceItems, isEmpty);
  });

  test('it is not told of a removal that throws', () {
    // The group sort reads the first row of a group, so removing that one makes
    // it read the next, which it cannot.
    rows = controller(
      group: GroupManager(
        options: [
          GroupOption<_Row, String>(
            id: 'g',
            valueBuilder: (row) => row.title,
            keyBuilder: (title) => title == 'other' ? 'other' : 'g',
            sortOption: ValueSortOption<String, int>(
              id: 'title',
              sortIdentifier: (title) => title == 'unreadable'
                  ? throw const FormatException('unreadable')
                  : title.length,
            ),
          ),
        ],
      ),
    )..addAll([_row('a'), _row('b', 'unreadable'), _row('c', 'other')]);
    final edits = <void Function()>[
      () => rows.remove('a'),
      () => rows.removeAll(['a']),
      () => rows.removeWhere((row) => row.id == 'a'),
      () => rows.applyDiff(removals: ['a']),
    ];
    overlay.log.clear();
    for (final edit in edits) {
      expect(edit, throwsFormatException);
    }
    expect(shown(), ['a:given', 'b:unreadable', 'c:other']);
    expect(overlay.log, isEmpty);
  });

  test('an item that is removed and comes back is taken as it is given', () {
    rows = controller()..addAll([_row('a'), _row('b')]);
    overlay
      ..titles.addAll({'a': 'A', 'c': 'C'})
      ..log.clear();
    rows.applyDiff(removals: ['a'], upserts: [_row('a', 'new'), _row('c')]);
    expect(shown(), ['b:given', 'a:new', 'c:C']);
    expect(overlay.log, ['lay c:given', 'removed a']);
  });

  group('a stream', () {
    late StreamController<Iterable<_Row>> snapshots;
    late StreamController<CollectionStreamEvent<_Row>> events;

    setUp(() {
      snapshots = StreamController.broadcast(sync: true);
      events = StreamController.broadcast(sync: true);
      rows = controller();
    });

    for (final diff in [true, false]) {
      test('tells it every snapshot, ${diff ? 'compared' : 'as a whole'}', () {
        rows.bindStream(snapshots.stream, diff: diff);
        overlay.titles['a'] = 'A';
        snapshots
          ..add([_row('a'), _row('b')])
          // Now the source has what is shown already, and lost a row.
          ..add([_row('a', 'A')]);
        expect(overlay.log, [
          'start', 'land', 'all a:given b:given', 'end', //
          'start', 'land', 'all a:A', 'end',
        ]);
        expect(shown(), ['a:A']);
      });
    }

    test('of events tells it each, before the listeners run', () {
      rows
        ..bindEvents(events.stream)
        ..addListener(() => overlay.log.add('told'));
      events
        ..add(CollectionStreamUpsert([_row('a')]))
        ..add(const CollectionStreamRemove<_Row>(['a']));
      expect(overlay.log, [
        'start', 'land', 'lay a:given', 'end', 'told', //
        'start', 'land', 'removed a', 'end', 'told',
      ]);
    });

    test('of events that wait for each other tells it once', () async {
      rows.bindEvents(events.stream, coalesce: const Duration(milliseconds: 1));
      events
        ..add(CollectionStreamUpsert([_row('a')]))
        ..add(CollectionStreamUpsert([_row('b')]));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(overlay.log, [
        'start', 'land', 'lay a:given', 'lay b:given', 'end', //
      ]);
    });
  });

  group('a page', () {
    late List<Completer<PageResponse<_Row>>> requests;

    setUp(() {
      requests = [];
      rows = controller(
        dataLoader: (request) {
          overlay.log.add('request');
          requests.add(Completer());
          return requests.last.future;
        },
      )..addListener(() => overlay.log.add('told'));
      overlay.titles['b'] = 'B';
    });

    Future<void> arrive(int request, List<_Row> items) async {
      requests[request].complete(
        PageResponse(items: items, nextToken: const PageToken.offset(1)),
      );
      await pumpEventQueue();
    }

    test('is asked for, and lands before the listeners run', () async {
      unawaited(rows.load());
      expect(overlay.log.where((line) => line != 'told'), ['start', 'request']);
      overlay.log.clear();
      await arrive(0, [_row('a'), _row('b')]);
      expect(overlay.log.take(4), [
        'land',
        'lay a:given b:given',
        'end',
        'told',
      ]);
      expect(shown(), ['a:given', 'b:B']);
    });

    test('before the first row is laid over once', () async {
      rows.addAll([_row('b', 'b')]);
      for (final items in [
        [_row('a')],
        [_row('c'), _row('b')],
      ]) {
        unawaited(rows.load(edge: PaginationEdge.leading));
        overlay.log.clear();
        await arrive(requests.length - 1, items);
        expect(
          overlay.log.where((line) => line.startsWith('lay')),
          hasLength(1),
        );
      }
      expect(shown(), ['c:given', 'b:B', 'a:given']);
    });

    test('that fails, is given up or comes after dispose ends', () async {
      List<String> ends() => [
        for (final line in overlay.log)
          if (line == 'start' || line == 'land' || line == 'end') line,
      ];

      final failed = expectLater(rows.load(), throwsStateError);
      requests[0].completeError(StateError('no'));
      await failed;
      expect(ends(), ['start', 'land', 'end']);

      overlay.log.clear();
      unawaited(rows.load());
      unawaited(rows.refresh());
      expect(ends(), ['start', 'land', 'end', 'start']);
      await arrive(1, [_row('late')]);
      expect(ends(), hasLength(4));
      rows.dispose();
      expect(ends(), hasLength(6));
      await arrive(2, [_row('a')]);
      expect(ends(), hasLength(6));
    });
  });

  group('rekey with CollectionOverlay', () {
    final groupField = ItemField<_Row>(
      id: 'group',
      read: (row) => row.group,
      write: (row, value) =>
          (id: row.id, title: row.title, group: value! as String),
    );

    group('Trace A: addKeyListener renames overlay on rekey', () {
      for (final hasNew in [false, true]) {
        test('preserves pending edit, skips overlay.removed, and updates '
            'selection.itemOf to overlaid item (hasNew: $hasNew)', () {
          final pending = _PendingOverlay();
          final c = CollectionController<_Row>(
            keyOf: (row) => row.id,
            overlay: pending,
          );
          addTearDown(c.dispose);
          c.addKeyListener(pending.rename);

          c.addAll([
            _row('r0', 'zero'),
            if (hasNew) _row('srv-1', 'Stale'),
            _row('r1', 'one'),
            _row('draft-1', 'Edited'),
          ]);
          pending.edits['draft-1'] = 'Edited';
          final oldDraft = c['draft-1']!;
          c.selection.select('draft-1', item: oldDraft, state: Tristate.yes);
          pending.log.clear();

          var controllerNotified = 0;
          c.addChangeListener(() => controllerNotified++);

          final selectionObserved = <(_Row?, Object?)>[];
          c.selection.addChangeListener(() {
            selectionObserved.add((c['srv-1'], c.selection.itemOf('srv-1')));
          });

          const serverItem = (id: 'srv-1', title: 'New', group: 'g');
          expect(c.rekey('draft-1', serverItem), isTrue);

          const expected = (id: 'srv-1', title: 'Edited', group: 'g');
          expect(
            pending.log,
            ['rename draft-1->srv-1', 'lay srv-1:New'],
            reason: 'must rename before single lay and never call removed',
          );
          expect(c.containsKey('draft-1'), isFalse);
          expect(c['srv-1'], expected);
          expect(
            [for (final row in c.sourceItems) '${row.id}:${row.title}'],
            ['r0:zero', 'r1:one', 'srv-1:Edited'],
          );
          expect(c.selection.isSelected('draft-1'), isFalse);
          expect(c.selection.isSelected('srv-1'), isTrue);
          expect(c.selection.itemOf('draft-1'), isNull);
          expect(c.selection.itemOf('srv-1'), expected);
          expect(selectionObserved, [(expected, expected)]);
          expect(controllerNotified, 1);
        });

        test('updates selection.itemOf when colliding target key was selected '
            '(hasNew: $hasNew)', () {
          if (!hasNew) return;
          final pending = _PendingOverlay();
          final c = CollectionController<_Row>(
            keyOf: (row) => row.id,
            overlay: pending,
          );
          addTearDown(c.dispose);
          c.addKeyListener(pending.rename);

          c.addAll([_row('srv-1', 'OldServer'), _row('draft-1', 'Edited')]);
          pending.edits['draft-1'] = 'Edited';
          c.selection.select(
            'srv-1',
            item: c['srv-1'],
            state: Tristate.yes,
          );
          pending.log.clear();

          const serverItem = (id: 'srv-1', title: 'New', group: 'g');
          expect(c.rekey('draft-1', serverItem), isTrue);

          const expected = (id: 'srv-1', title: 'Edited', group: 'g');
          expect(pending.log, ['rename draft-1->srv-1', 'lay srv-1:New']);
          expect(c['srv-1'], expected);
          expect(c.selection.itemOf('srv-1'), expected);
        });

        test('delete tombstone in renamed overlay hides newKey without '
            'overlay.removed and cleans selection (hasNew: $hasNew)', () {
          final selection = SelectionManager();
          addTearDown(selection.dispose);
          final foreign = CollectionController<_Row>(
            keyOf: (row) => row.id,
            selection: selection,
          )..addAll([_row('srv-1', 'Foreign')]);
          addTearDown(foreign.dispose);

          final pending = _PendingOverlay();
          final c = CollectionController<_Row>(
            keyOf: (row) => row.id,
            selection: selection,
            overlay: pending,
          );
          addTearDown(c.dispose);
          c.addKeyListener(pending.rename);

          c.addAll([
            _row('r0', 'zero'),
            _row('draft-1', 'Draft'),
            if (hasNew) _row('srv-1', 'Old'),
          ]);
          pending.tombstones.add('draft-1');
          c.selectAll();
          selection
            ..select('draft-1', state: Tristate.no)
            ..select('draft-1', scope: 'normal')
            ..selectAllExcept(except: ['draft-1'], scope: 'query');
          if (!hasNew) {
            selection
              ..select('srv-1', scope: 'foreignNormal', state: Tristate.yes)
              ..selectAllExcept(except: ['srv-1'], scope: 'foreignQuery');
          } else {
            selection
              ..select('srv-1', state: Tristate.no)
              ..select('srv-1', scope: 'normal')
              ..selectAllExcept(
                except: ['draft-1', 'srv-1'],
                scope: 'query',
              );
          }
          pending.log.clear();

          const serverItem = (id: 'srv-1', title: 'New', group: 'g');
          expect(c.rekey('draft-1', serverItem), isTrue);

          expect(pending.log, ['rename draft-1->srv-1', 'lay srv-1:New']);
          expect(c.containsKey('draft-1'), isFalse);
          expect(c.containsKey('srv-1'), isFalse);
          expect(c.keysLeftOut(), isEmpty);
          expect(selection.allSelectedIn(), {'r0'});
          expect(selection.countAllIn(), 1);
          expect(selection.allSelectedIn(scope: 'normal'), isEmpty);
          expect(selection.excludedKeys(scope: 'query'), isEmpty);
          if (!hasNew) {
            // Transient rollback must not disturb another controller's
            // selection on srv-1 when srv-1 was never in c.
            expect(selection.allSelectedIn(scope: 'foreignNormal'), {'srv-1'});
            expect(selection.excludedKeys(scope: 'foreignQuery'), {'srv-1'});
          }
        });
      }

      test(
        'delete tombstone on sole item clears held selectAll scope cleanly',
        () {
          final pending = _PendingOverlay();
          final c = CollectionController<_Row>(
            keyOf: (row) => row.id,
            overlay: pending,
          );
          addTearDown(c.dispose);
          c
            ..addKeyListener(pending.rename)
            ..add(_row('draft-1', 'Draft'))
            ..selectAll();
          pending.tombstones.add('draft-1');
          pending.log.clear();

          expect(c.rekey('draft-1', _row('srv-1', 'New')), isTrue);

          expect(pending.log, ['rename draft-1->srv-1', 'lay srv-1:New']);
          expect(c.sourceItems, isEmpty);
          expect(c.selection.isEmpty, isTrue);
          expect(c.keysLeftOut(), isNull);
        },
      );
    });

    group('Trace B: overlay renamed before rekey', () {
      for (final hasNew in [false, true]) {
        for (final withKeyListener in [false, true]) {
          test('preserves pending edit without overlay.removed and updates '
              'selection.itemOf (hasNew: $hasNew, '
              'withKeyListener: $withKeyListener)', () {
            final pending = _PendingOverlay();
            final c = CollectionController<_Row>(
              keyOf: (row) => row.id,
              overlay: pending,
            );
            addTearDown(c.dispose);
            final heard = <(String, String, bool)>[];
            if (withKeyListener) {
              c.addKeyListener((oldKey, newKey) {
                heard.add((oldKey, newKey, c.containsKey(newKey)));
              });
            }

            c.addAll([
              _row('r0', 'zero'),
              if (hasNew) _row('srv-1', 'OldServer'),
              _row('draft-1', 'Edited'),
            ]);
            // Caller already renamed overlay before calling rekey.
            pending.edits['srv-1'] = 'Edited';
            c.selection.select(
              'draft-1',
              item: c['draft-1'],
              state: Tristate.yes,
            );
            pending.log.clear();

            const serverItem = (id: 'srv-1', title: 'New', group: 'g');
            expect(c.rekey('draft-1', serverItem), isTrue);

            const expected = (id: 'srv-1', title: 'Edited', group: 'g');
            expect(pending.log, ['lay srv-1:New']);
            expect(c.containsKey('draft-1'), isFalse);
            expect(c['srv-1'], expected);
            expect(c.selection.isSelected('srv-1'), isTrue);
            expect(c.selection.itemOf('srv-1'), expected);
            expect(c.selection.itemOf('draft-1'), isNull);
            if (withKeyListener) {
              expect(heard, [('draft-1', 'srv-1', true)]);
            }
          });

          test('delete tombstone hides newKey without overlay.removed and '
              'cleans selection (hasNew: $hasNew, '
              'withKeyListener: $withKeyListener)', () {
            final pending = _PendingOverlay();
            final c = CollectionController<_Row>(
              keyOf: (row) => row.id,
              overlay: pending,
            );
            addTearDown(c.dispose);
            if (withKeyListener) {
              c.addKeyListener((_, _) {});
            }

            c.addAll([
              _row('r0', 'zero'),
              if (hasNew) _row('srv-1', 'OldServer'),
              _row('draft-1', 'Draft'),
            ]);
            // Caller already renamed tombstone before calling rekey.
            pending.tombstones.add('srv-1');
            c.selectAll();
            c.selection
              ..select('draft-1', state: Tristate.no)
              ..select('draft-1', scope: 'normal')
              ..selectAllExcept(
                except: ['draft-1', if (hasNew) 'srv-1'],
                scope: 'query',
              );
            if (hasNew) {
              c.selection
                ..select('srv-1', state: Tristate.no)
                ..select('srv-1', scope: 'normal');
            }
            pending.log.clear();

            expect(c.rekey('draft-1', _row('srv-1', 'New')), isTrue);

            expect(pending.log, ['lay srv-1:New']);
            expect(c.containsKey('draft-1'), isFalse);
            expect(c.containsKey('srv-1'), isFalse);
            expect(c.keysLeftOut(), isEmpty);
            expect(c.selection.allSelectedIn(), {'r0'});
            expect(c.selection.countAllIn(), 1);
            expect(c.selection.allSelectedIn(scope: 'normal'), isEmpty);
            expect(c.selection.excludedKeys(scope: 'query'), isEmpty);
          });
        }
      }
    });

    group('interoperability with CollectionEdits, grouping, and errors', () {
      for (final editsFirst in [true, false]) {
        test('CollectionEdits + Trace A overlay work cleanly regardless of '
            'listener order (editsFirst: $editsFirst)', () async {
          final pending = _PendingOverlay();
          final c = CollectionController<_Row>(
            keyOf: (row) => row.id,
            overlay: pending,
          )..add(_row('r0', 'zero'));
          addTearDown(c.dispose);

          late final CollectionEdits<_Row> edits;
          if (editsFirst) {
            edits = CollectionEdits(c);
            c.addKeyListener(pending.rename);
          } else {
            c.addKeyListener(pending.rename);
            edits = CollectionEdits(c);
          }
          addTearDown(edits.dispose);

          edits
            ..add(_row('draft-1', 'Draft'))
            ..setFields([FieldChange('draft-1', groupField, 'g2')]);
          pending.edits['draft-1'] = 'Edited';
          pending.log.clear();

          expect(
            c.rekey('draft-1', (id: 'srv-1', title: 'New', group: 'g2')),
            isTrue,
          );

          expect(pending.log, ['rename draft-1->srv-1', 'lay srv-1:New']);
          expect(c['srv-1'], (id: 'srv-1', title: 'Edited', group: 'g2'));
          expect(edits.dirtyKeys, {'srv-1'});

          await edits.undo();
          expect(c['srv-1'], (id: 'srv-1', title: 'Edited', group: 'g'));
          await edits.undo();
          expect(c.containsKey('srv-1'), isFalse);
          expect(pending.edits.containsKey('srv-1'), isFalse);
          await edits.redo();
          expect(c['srv-1'], (id: 'srv-1', title: 'New', group: 'g'));
          await edits.redo();
          expect(c['srv-1'], (id: 'srv-1', title: 'New', group: 'g2'));
        });
      }

      test('Trace A overlay changing group places item in overlaid group with '
          'single notification and coherent projection', () {
        final pending = _PendingOverlay();
        final group = GroupManager<_Row>(
          options: [
            GroupOption<_Row, String>(
              id: 'group',
              valueBuilder: (row) => row.group,
            ),
          ],
        );
        addTearDown(group.dispose);
        final c = CollectionController<_Row>(
          keyOf: (row) => row.id,
          group: group,
          overlay: pending,
        )..addAll([_row('r0', 'zero'), _row('draft-1', 'Draft')]);
        addTearDown(c.dispose);
        final projection = CollectionProjection<_Row>(controller: c);
        addTearDown(projection.dispose);
        c.addKeyListener(pending.rename);

        pending
          ..edits['draft-1'] = 'Edited'
          ..groups['draft-1'] = 'g2'
          ..log.clear();

        var notified = 0;
        c.addChangeListener(() => notified++);

        expect(
          c.rekey('draft-1', (id: 'srv-1', title: 'New', group: 'g')),
          isTrue,
        );

        expect(pending.log, ['rename draft-1->srv-1', 'lay srv-1:New']);
        expect(c['srv-1'], (id: 'srv-1', title: 'Edited', group: 'g2'));
        expect(notified, 1);
        final items = [
          for (var i = 0; i < projection.totalSlots; i++)
            if (!projection.isHeader(i)) projection.getItem(i),
        ];
        expect(items, [
          (id: 'r0', title: 'zero', group: 'g'),
          (id: 'srv-1', title: 'Edited', group: 'g2'),
        ]);
      });

      test('newKey == key applies overlay.lay without calling overlay.removed '
          'or addKeyListener', () {
        final pending = _PendingOverlay();
        final c = CollectionController<_Row>(
          keyOf: (row) => row.id,
          overlay: pending,
        )..add(_row('srv-1', 'Old'));
        addTearDown(c.dispose);
        c.addKeyListener((_, _) => fail('same key must not call keyListener'));
        pending.edits['srv-1'] = 'Edited';
        pending.log.clear();

        expect(c.rekey('srv-1', _row('srv-1', 'Server')), isTrue);

        expect(pending.log, ['lay srv-1:Server']);
        expect(c['srv-1'], (id: 'srv-1', title: 'Edited', group: 'g'));
      });

      test('throwing overlay.lay during Trace A rolls back transient insert '
          'and replays deferred selection removals', () {
        final pending = _PendingOverlay();
        final c = CollectionController<_Row>(
          keyOf: (row) => row.id,
          overlay: pending,
        )..addAll([_row('r0', 'zero'), _row('draft-1', 'Draft')]);
        addTearDown(c.dispose);
        c
          ..addKeyListener(pending.rename)
          ..selectAll();
        c.selection
          ..select('draft-1', state: Tristate.no)
          ..select('draft-1', scope: 'normal');
        pending
          ..edits['draft-1'] = 'Edited'
          ..throwOnLay = true
          ..log.clear();

        expect(
          () => c.rekey('draft-1', _row('srv-1', 'New')),
          throwsStateError,
        );

        expect(pending.log, ['rename draft-1->srv-1', 'lay srv-1:New']);
        expect(c.containsKey('draft-1'), isFalse);
        expect(c.containsKey('srv-1'), isFalse);
        expect(c.keysLeftOut(), isEmpty);
        expect(c.selection.allSelectedIn(), {'r0'});
        expect(c.selection.allSelectedIn(scope: 'normal'), isEmpty);
      });

      test('key listener removing or updating newKey is respected when overlay '
          'is attached', () {
        final pending1 = _PendingOverlay()..edits['draft-1'] = 'Edited';
        final c1 = CollectionController<_Row>(
          keyOf: (row) => row.id,
          overlay: pending1,
        )..addAll([_row('r0', 'zero'), _row('draft-1', 'Draft')]);
        addTearDown(c1.dispose);
        c1.addKeyListener((_, newKey) => c1.remove(newKey));
        pending1.log.clear();

        expect(c1.rekey('draft-1', _row('srv-1', 'New')), isTrue);
        expect(c1.containsKey('srv-1'), isFalse);
        expect(pending1.log, ['removed srv-1']);

        final pending2 = _PendingOverlay()..edits['srv-1'] = 'Overlaid';
        final c2 = CollectionController<_Row>(
          keyOf: (row) => row.id,
          overlay: pending2,
        )..addAll([_row('r0', 'zero'), _row('draft-1', 'Draft')]);
        addTearDown(c2.dispose);
        c2.addKeyListener((_, newKey) {
          c2.update(
            newKey,
            (row) => (id: row.id, title: 'ByListener', group: 'g2'),
          );
        });
        pending2.log.clear();

        expect(c2.rekey('draft-1', _row('srv-1', 'New')), isTrue);
        expect(c2['srv-1'], (id: 'srv-1', title: 'Overlaid', group: 'g2'));
        expect(pending2.log, ['lay srv-1:ByListener']);
      });
    });
  });
}

/// Overlay that models a real optimistic layer: pending edits and tombstones
/// are dropped by [removed], and moved from oldKey to newKey by [rename].
final class _PendingOverlay implements CollectionOverlay<_Row> {
  final edits = <String, String>{};
  final groups = <String, String>{};
  final tombstones = <String>{};
  final log = <String>[];
  bool throwOnLay = false;

  @override
  bool get isEmpty => edits.isEmpty && groups.isEmpty && tombstones.isEmpty;

  void rename(String oldKey, String newKey) {
    log.add('rename $oldKey->$newKey');
    if (edits.containsKey(oldKey)) {
      edits[newKey] = edits.remove(oldKey)!;
    }
    if (groups.containsKey(oldKey)) {
      groups[newKey] = groups.remove(oldKey)!;
    }
    if (tombstones.remove(oldKey)) {
      tombstones.add(newKey);
    }
  }

  @override
  Map<String, _Row> lay(Map<String, _Row> items, {required bool replaces}) {
    log.add(
      '${replaces ? 'all' : 'lay'} '
      '${items.values.map((row) => '${row.id}:${row.title}').join(' ')}',
    );
    if (throwOnLay) throw StateError('overlay lay failed');
    return {
      for (final MapEntry(:key, value: row) in items.entries)
        if (!tombstones.contains(key))
          key: (
            id: key,
            title: edits[key] ?? row.title,
            group: groups[key] ?? row.group,
          ),
    };
  }

  @override
  void removed(Iterable<String> keys) {
    log.add('removed ${keys.join(' ')}');
    for (final key in keys) {
      edits.remove(key);
      groups.remove(key);
      tombstones.remove(key);
    }
  }

  @override
  void Function(void Function() store) startLoad() =>
      (store) => store();
}
