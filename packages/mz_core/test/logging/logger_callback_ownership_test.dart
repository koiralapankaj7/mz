import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

LogEntry entry(String name) => LogEntry(
  name: name,
  level: LogLevel.info,
  timestamp: DateTime.utc(2026),
);

class RecordingOutput extends LogOutput {
  final delivered = <String>[];
  @override
  void writeEntry(LogEntry entry) => delivered.add(entry.name);
  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) =>
      delivered.add('${group.title}:${entries.map((e) => e.name).join(',')}');
  @override
  Future<void> flush() async {}
}

void main() {
  for (final route in ['filter', 'observer']) {
    for (final change in ['replace', 'reuse object', 'complete']) {
      test('$route $change cannot redirect a grouped entry', () {
        final output = RecordingOutput();
        const original = LogGroup(id: 'g', title: 'original', description: '');
        var observed = 0;
        var changed = false;
        late MZLogger logger;
        void mutate(LogEntry item) {
          if (item.name != 'old' || changed) return;
          changed = true;
          switch (change) {
            case 'replace':
              logger.startGroup(
                const LogGroup(id: 'g', title: 'replacement', description: ''),
              );
            case 'reuse object':
              logger.startGroup(original);
            case 'complete':
              logger.completeGroup('g');
          }
        }

        logger = MZLogger(
          output: output,
          filter: (item, _) {
            if (route == 'filter') mutate(item);
            return false;
          },
          observer: (item, _) {
            observed++;
            if (route == 'observer') mutate(item);
          },
        );
        addTearDown(logger.dispose);
        logger
          ..startGroup(original)
          ..logEntry(entry('retained'), groupId: 'g');
        expect(logger.logEntry(entry('old'), groupId: 'g'), isFalse);
        expect(observed, route == 'filter' ? 1 : 2);
        if (change == 'complete') {
          expect(output.delivered, ['original:retained']);
        } else {
          expect(logger.logEntry(entry('new'), groupId: 'g'), isTrue);
          logger.completeGroup('g');
          expect(output.delivered, [
            '${change == 'replace' ? 'replacement' : 'original'}:new',
          ]);
        }
      });
    }
    for (final grouped in [false, true]) {
      test(
        '$route disposal stops ${grouped ? 'grouped' : 'direct'} delivery',
        () {
          final output = RecordingOutput();
          var observed = 0;
          late MZLogger logger;
          logger = MZLogger(
            output: output,
            filter: (_, _) {
              if (route == 'filter') logger.dispose();
              return false;
            },
            observer: (_, _) {
              observed++;
              if (route == 'observer') logger.dispose();
            },
          );
          if (grouped) {
            logger.startGroup(
              const LogGroup(id: 'g', title: 'g', description: ''),
            );
          }
          expect(
            logger.logEntry(entry('old'), groupId: grouped ? 'g' : null),
            isFalse,
          );
          expect(observed, route == 'filter' ? 0 : 1);
          expect(output.delivered, isEmpty);
          expect(logger.logEntry(entry('late')), isFalse);
        },
      );
    }
    test('$route is not called for a missing target', () {
      final output = RecordingOutput();
      late MZLogger logger;
      void create(LogEntry item) {
        if (item.name == 'old') {
          logger.startGroup(
            const LogGroup(id: 'g', title: 'created', description: ''),
          );
        }
      }

      logger = MZLogger(
        output: output,
        filter: (item, _) {
          if (route == 'filter') create(item);
          return false;
        },
        observer: (item, _) {
          if (route == 'observer') create(item);
        },
      );
      addTearDown(logger.dispose);
      expect(logger.logEntry(entry('old'), groupId: 'g'), isFalse);
      expect(logger.logEntry(entry('new'), groupId: 'g'), isFalse);
      expect(output.delivered, isEmpty);
    });
    test('async $route restart preserves FIFO group ownership', () async {
      final output = RecordingOutput();
      final observed = <String>[];
      late AsyncLogger logger;
      void restart(LogEntry item) {
        if (item.name == 'old') {
          logger
            ..startGroup(
              const LogGroup(id: 'g', title: 'replacement', description: ''),
            )
            ..logEntry(entry('new'), groupId: 'g');
        }
      }

      logger = AsyncLogger(
        output: output,
        batchSize: 1,
        filter: (item, _) {
          if (route == 'filter') restart(item);
          return false;
        },
        observer: (item, group) {
          observed.add('${group?.title}:${item.name}');
          if (route == 'observer') restart(item);
        },
      );
      addTearDown(logger.dispose);
      logger
        ..startGroup(
          const LogGroup(id: 'g', title: 'original', description: ''),
        )
        ..logEntry(entry('old'), groupId: 'g')
        ..completeGroup('g');
      for (var i = 0; i < 1000 && observed.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      await logger.close();
      expect(observed, ['original:old', 'replacement:new']);
      expect(output.delivered, ['original:old', 'replacement:new']);
      expect(logger.pendingCount, 0);
    });
  }
  test('nested observer delivery preserves the original live buffer', () {
    final output = RecordingOutput();
    late MZLogger logger;
    logger = MZLogger(
      output: output,
      observer: (item, _) {
        if (item.name == 'outer') {
          logger.logEntry(entry('inner'), groupId: 'g');
        }
      },
    );
    addTearDown(logger.dispose);
    logger
      ..startGroup(const LogGroup(id: 'g', title: 'g', description: ''))
      ..logEntry(entry('outer'), groupId: 'g')
      ..completeGroup('g');
    expect(output.delivered, ['g:inner,outer']);
  });
}
