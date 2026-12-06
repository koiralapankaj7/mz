import 'package:mz_collection/scheduling.dart';
import 'package:test/test.dart';

DateTime _d(int month, int day) => DateTime.utc(2026, month, day);

ScheduleTask<String> _t(String key, int from, int to, {String? parent}) =>
    ScheduleTask(key: key, start: _d(3, from), end: _d(3, to), parent: parent);

void main() {
  group('conflicts', () {
    test('each link type checks its own ends', () {
      final schedule = Schedule<String>(
        tasks: [_t('a', 1, 5), _t('b', 6, 8), _t('c', 3, 4), _t('d', 2, 9)],
        links: const [
          ScheduleLink(from: 'a', to: 'b'), // holds
          ScheduleLink(from: 'a', to: 'c'), // c starts before a ends
          ScheduleLink(
            from: 'a',
            to: 'c',
            type: DependencyType.startToStart,
          ), // holds
          ScheduleLink(
            from: 'd',
            to: 'b',
            type: DependencyType.finishToFinish,
          ), // b ends before d
          ScheduleLink(
            from: 'b',
            to: 'a',
            type: DependencyType.startToFinish,
          ), // a ends before b starts
          ScheduleLink(from: 'a', to: 'b', lag: 2), // b must wait 2 more
        ],
      );
      expect(schedule.conflicts(), {
        const ScheduleLink(from: 'a', to: 'c'),
        const ScheduleLink(
          from: 'd',
          to: 'b',
          type: DependencyType.finishToFinish,
        ),
        const ScheduleLink(
          from: 'b',
          to: 'a',
          type: DependencyType.startToFinish,
        ),
        const ScheduleLink(from: 'a', to: 'b', lag: 2),
      });
    });

    test('links to unknown or undated tasks are ignored', () {
      final schedule = Schedule<String>(
        tasks: [
          _t('a', 1, 5),
          const ScheduleTask(key: 'x'),
        ],
        links: const [
          ScheduleLink(from: 'a', to: 'x'),
          ScheduleLink(from: 'a', to: 'missing'),
        ],
      );
      expect(schedule.conflicts(), isEmpty);
      expect(schedule.resolve(), isEmpty);
    });
  });

  test('resolve moves waiting tasks later, keeping their length', () {
    final schedule = Schedule<String>(
      tasks: [_t('a', 1, 5), _t('b', 3, 4), _t('c', 2, 3), _t('d', 20, 21)],
      links: const [
        ScheduleLink(from: 'a', to: 'b'),
        ScheduleLink(from: 'b', to: 'c', lag: 1),
        ScheduleLink(from: 'a', to: 'd'), // already fine
      ],
    );
    expect(schedule.resolve(), {
      'b': (start: _d(3, 6), end: _d(3, 7)),
      'c': (start: _d(3, 9), end: _d(3, 10)),
    });
    expect(schedule.resolve(pinned: {'b'}), {
      'c': (start: _d(3, 6), end: _d(3, 7)),
    });
  });

  test('the critical path ends the plan', () {
    // a -> b -> c ends last; x is loose; a -> y has 3 days of slack.
    final schedule = Schedule<String>(
      tasks: [
        _t('a', 1, 4),
        _t('b', 5, 9),
        _t('c', 10, 15),
        _t('x', 2, 3),
        _t('y', 5, 12),
      ],
      links: const [
        ScheduleLink(from: 'a', to: 'b'),
        ScheduleLink(from: 'b', to: 'c'),
        ScheduleLink(from: 'a', to: 'y'),
      ],
    );
    final path = schedule.criticalPath();
    expect(path.tasks, {'a', 'b', 'c'});
    expect(path.links, {
      const ScheduleLink(from: 'a', to: 'b'),
      const ScheduleLink(from: 'b', to: 'c'),
    });
    expect(schedule.slack(), {'a': 0, 'b': 0, 'c': 0, 'x': 12, 'y': 3});
  });

  test('cycles are found and left out of ordering', () {
    final schedule = Schedule<String>(
      tasks: [_t('a', 1, 2), _t('b', 3, 4), _t('c', 5, 6), _t('d', 7, 8)],
      links: const [
        ScheduleLink(from: 'a', to: 'b'),
        ScheduleLink(from: 'b', to: 'c'),
        ScheduleLink(from: 'c', to: 'b'),
      ],
    );
    expect(schedule.cycles(), [
      {'b', 'c'},
    ]);
    expect(schedule.resolve, returnsNormally);
  });

  test('parents span their children, nested', () {
    final schedule = Schedule<String>(
      tasks: [
        const ScheduleTask(key: 'epic'),
        const ScheduleTask(key: 'story', parent: 'epic'),
        _t('t1', 4, 6, parent: 'story'),
        _t('t2', 2, 3, parent: 'story'),
        _t('t3', 10, 12, parent: 'epic'),
        _t('dated', 1, 30),
        _t('kid', 2, 3, parent: 'dated'),
      ],
    );
    expect(schedule.rollUp(), {
      'epic': (start: _d(3, 2), end: _d(3, 12)),
      'story': (start: _d(3, 2), end: _d(3, 6)),
    });
    expect(schedule.rollUp(overrideDated: true)['dated'], (
      start: _d(3, 2),
      end: _d(3, 3),
    ));
  });
}
