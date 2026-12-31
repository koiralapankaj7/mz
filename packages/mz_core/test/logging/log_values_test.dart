import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

void main() {
  test('text and JSON keep the entry of a value whose toString throws', () {
    for (final value in [
      _Hostile(),
      [
        1,
        {'inner': _Hostile()},
      ],
      Iterable.generate(3, (index) => throw StateError('$index')),
      {_Hostile(): 1},
    ]) {
      for (final line in _write({'before': 'b', 'value': value, 'after': 2})) {
        expect(line, contains('charge failed'));
        expect(line, contains('before'));
        expect(line, contains('after'));
      }
    }
    expect(
      _write({'value': _Hostile()}),
      everyElement(contains("Instance of '_Hostile'")),
    );
  });

  test('text shows no more of an object than its toString', () {
    final [text, compact, _] = _write({
      'session': _Session(),
      'hostile': _Hostile(),
    });
    expect(text, contains('Session(bob)'));
    expect(text, isNot(contains('hunter2')));
    expect((jsonDecode(compact) as Map)['session'], {'balance': 'hunter2'});
  });

  for (final sanitizer in [null, const LogSanitizer()]) {
    final masked = sanitizer == null ? '' : ', masked';
    test('text shows no more of a result or a reason than its toString, JSON '
        'the JSON of a result$masked', () async {
      final text = <String>[];
      final json = <String>[];
      final queued = <String>[];
      for (final output in [
        _Text(text.add, sanitizer: sanitizer),
        QueuedLogOutput(
          writeBatch: (entries) async =>
              entries.forEach(_Text(queued.add).writeEntry),
          sanitizer: sanitizer,
        ),
        JsonOutput(
          prettyPrint: false,
          writer: json.add,
          sanitizer: sanitizer,
        ),
        JsonOutput(writer: json.add, sanitizer: sanitizer),
      ]) {
        final manager = EventManager<int>(logger: EventLogger(output: output));
        for (final isAsync in [false, true]) {
          await manager.enqueue(_Give(_Session(), isAsync: isAsync));
          final canceled = _Give(null, isAsync: true);
          if (isAsync) manager.pauseEvents();
          final ended = Future<Object?>.value(manager.enqueue(canceled));
          canceled.cancel(reason: _Session());
          manager.resumeEvents();
          await ended;
        }
        await output.flush();
        manager.dispose();
      }
      for (final lines in [text, queued]) {
        expect('Session(bob)'.allMatches(lines.join()), hasLength(8));
        expect(lines.join(), isNot(contains('hunter2')));
      }
      expect('"balance"'.allMatches(json.join()), hasLength(4));
    });
  }

  test('an object inside itself is written once', () {
    for (final (value, expected) in [
      (_Json((self) => self), '[Circular]'),
      (_Json((self) => {'self': self}), {'self': '[Circular]'}),
      (
        _Json(
          (self) => [
            _Json((_) => {'owner': self}),
          ],
        ),
        [
          {'owner': '[Circular]'},
        ],
      ),
    ]) {
      final [_, compact, pretty] = _write({'value': value});
      expect((jsonDecode(compact) as Map)['value'], expected);
      expect((jsonDecode(pretty) as Map)['value'], expected);
    }
  });

  test('an object beside itself is written each time', () {
    final value = _Json((_) => 'x');
    final [_, compact, _] = _write({
      'value': [value, value],
    });
    expect((jsonDecode(compact) as Map)['value'], ['x', 'x']);
  });

  test('the result of an event passes a sanitizer whatever it is', () async {
    final entries = <LogEntry>[];
    final errors = <Object>[];
    final manager = EventManager<int>(
      logger: EventLogger(
        output: _Sanitized(entries.add),
        onError: (error, _) => errors.add(error),
      ),
    );
    for (final isAsync in [false, true]) {
      for (final (result, expected) in [
        (Uri.parse('https://a.b/c?token=secret'), startsWith('https://a.b/c?')),
        (DateTime.utc(2026), '2026-01-01T00:00:00.000Z'),
        (_Hostile(), "Instance of '_Hostile'"),
        (_Json((_) => {'token': 'secret'}), {'token': '********'}),
      ]) {
        entries.clear();
        await manager.enqueue(_Give(result, isAsync: isAsync));
        final done = entries.singleWhere((entry) => entry.name == 'Completed');
        expect(done.metadata, {'data': expected});
      }
    }
    expect(errors, isEmpty);
    expect(entries.map((entry) => '$entry'), isNot(contains('secret')));
    manager.dispose();
  });

  test('an error or a reason whose toString throws is logged', () async {
    final entries = <LogEntry>[];
    final manager = EventManager<int>(
      logger: EventLogger(output: _Sanitized(entries.add)),
    );
    for (final isAsync in [false, true]) {
      entries.clear();
      await manager.enqueue(
        _Give(null, error: _Hostile(), isAsync: isAsync),
        onError: (_) {},
      );
      expect(entries.last.name, 'Error');
      expect(entries.last.message, "Error: Instance of '_Hostile'");
      entries.clear();
      final canceled = _Give(null, isAsync: true);
      if (isAsync) manager.pauseEvents();
      final ended = Future<Object?>.value(manager.enqueue(canceled));
      canceled.cancel(reason: _Hostile());
      manager.resumeEvents();
      await ended;
      expect(entries.last.name, 'Cancelled');
      expect(entries.last.message, "Instance of '_Hostile'");
    }
    manager.dispose();
  });

  test('random values are written in full around what throws', () {
    for (final seed in fuzzSeeds(300)) {
      final random = Random(seed);
      final metadata = <String, Object?>{};
      final expected = <String, Object?>{};
      for (var i = 0; i < 4; i++) {
        final (value, json) = _randomValue(random, [], 4);
        metadata['key$i'] = value;
        expected['key$i'] = json;
      }
      final [text, compact, pretty] = _write(metadata);
      expect(text, contains('charge failed'), reason: 'seed $seed');
      for (final line in [compact, pretty]) {
        final written = jsonDecode(line) as Map;
        expect(
          {for (final key in expected.keys) key: written[key]},
          expected,
          reason: 'seed $seed',
        );
      }
    }
  });
}

/// A random value and the JSON that a log makes of it, in the containers and
/// objects of [parents].
(Object?, Object?) _randomValue(
  Random random,
  List<Object> parents,
  int depth,
) {
  switch (random.nextInt(depth == 0 ? 7 : 11)) {
    case 0:
      return (null, null);
    case 1:
      final number = random.nextInt(100);
      return (number, number);
    case 2:
      return (double.nan, 'NaN');
    case 3:
      return (LogLevel.info, 'info');
    case 4:
      return (_Hostile(), "Instance of '_Hostile'");
    case 5:
      return (DateTime.utc(2026), '2026-01-01T00:00:00.000Z');
    case 6:
      if (parents.isEmpty) return ('root', 'root');
      return (parents[random.nextInt(parents.length)], '[Circular]');
    case 7 || 8:
      final value = <Object?>[];
      final json = <Object?>[];
      for (var i = random.nextInt(4); i > 0; i--) {
        final (item, itemJson) = _randomValue(random, [
          ...parents,
          value,
        ], depth - 1);
        value.add(item);
        json.add(itemJson);
      }
      return (value, json);
    case 9:
      final value = <Object?, Object?>{};
      final json = <String, Object?>{};
      for (var i = random.nextInt(4); i > 0; i--) {
        final (item, itemJson) = _randomValue(random, [
          ...parents,
          value,
        ], depth - 1);
        value[i] = item;
        json['$i'] = itemJson;
      }
      return (value, json);
    default:
      Object? content;
      final value = _Json((_) => content);
      final (inner, json) = _randomValue(random, [
        ...parents,
        value,
      ], depth - 1);
      content = inner;
      return (value, json);
  }
}

/// The entry with [metadata] as text, compact and pretty JSON.
List<String> _write(Map<String, Object?> metadata) {
  final lines = <String>[];
  for (final output in [
    _Text(lines.add),
    JsonOutput(prettyPrint: false, writer: lines.add),
    JsonOutput(writer: lines.add),
  ]) {
    MZLogger(
      output: output,
      onError: (error, stack) => Error.throwWithStackTrace(error, stack!),
    ).error('charge failed', metadata: metadata);
  }
  expect(lines, hasLength(3));
  return lines;
}

final class _Text extends ConsoleOutput {
  _Text(this._write, {super.sanitizer});
  final void Function(String) _write;
  @override
  void Function(String) get writeMessage => _write;
}

final class _Sanitized extends LogOutput {
  _Sanitized(this._write) : super(sanitizer: const LogSanitizer());
  final void Function(LogEntry) _write;
  @override
  void writeEntry(LogEntry entry) => _write(sanitizer!.sanitizeEntry(entry));
  @override
  Future<void> flush() async {}
}

final class _Hostile {
  @override
  String toString() => throw StateError('no text');
}

/// It keeps to itself what its JSON holds.
final class _Session {
  Map<String, Object?> toJson() => {'balance': 'hunter2'};

  @override
  String toString() => 'Session(bob)';
}

final class _Json {
  _Json(this._content);
  final Object? Function(_Json self) _content;
  Object? toJson() => _content(this);
}

final class _Give extends BaseEvent<int> {
  _Give(this.result, {required this.isAsync, this.error});
  final Object? result;
  final Object? error;
  final bool isAsync;

  @override
  FutureOr<Object?> buildAction(EventManager<int> manager) =>
      isAsync ? Future.delayed(Duration.zero, _run) : _run();

  Object? _run() {
    if (error case final error?) Error.throwWithStackTrace(error, .current);
    return result;
  }
}
