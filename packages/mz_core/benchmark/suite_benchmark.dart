import 'dart:async';

import 'package:mz_core/mz_core.dart';

const int _measuredRuns = 7;
const int _warmupRuns = 2;

int _sink = 0;

final class _BenchResult {
  const _BenchResult(this.name, this.nsPerOp, this.opsPerSec);
  final String name;
  final double nsPerOp;
  final double opsPerSec;
}

_BenchResult _runSync(
  String name,
  int opsPerRun,
  void Function(int ops) body,
) {
  for (var i = 0; i < _warmupRuns; i++) {
    body(opsPerRun);
  }
  final samplesNs = <double>[];
  final sw = Stopwatch();
  for (var i = 0; i < _measuredRuns; i++) {
    sw
      ..reset()
      ..start();
    body(opsPerRun);
    sw.stop();
    samplesNs.add((sw.elapsedMicroseconds * 1000.0) / opsPerRun);
  }
  samplesNs.sort();
  final medianNs = samplesNs[_measuredRuns ~/ 2];
  final opsPerSec = medianNs > 0 ? 1e9 / medianNs : double.infinity;
  return _BenchResult(name, medianNs, opsPerSec);
}

Future<_BenchResult> _runAsync(
  String name,
  int opsPerRun,
  Future<void> Function(int ops) body,
) async {
  for (var i = 0; i < _warmupRuns; i++) {
    await body(opsPerRun);
  }
  final samplesNs = <double>[];
  final sw = Stopwatch();
  for (var i = 0; i < _measuredRuns; i++) {
    sw
      ..reset()
      ..start();
    await body(opsPerRun);
    sw.stop();
    samplesNs.add((sw.elapsedMicroseconds * 1000.0) / opsPerRun);
  }
  samplesNs.sort();
  final medianNs = samplesNs[_measuredRuns ~/ 2];
  final opsPerSec = medianNs > 0 ? 1e9 / medianNs : double.infinity;
  return _BenchResult(name, medianNs, opsPerSec);
}

void Function() _microtaskTurn(void Function() callback) {
  var cancelled = false;
  scheduleMicrotask(() {
    if (!cancelled) callback();
  });
  return () => cancelled = true;
}

final class _SyncEvent extends BaseEvent<int> {
  _SyncEvent(this.value);
  final int value;

  @override
  FutureOr<Object?> buildAction(EventManager<int> manager) => value;
}

final class _AsyncEvent extends BaseEvent<int> {
  _AsyncEvent(this.value);
  final int value;

  @override
  FutureOr<Object?> buildAction(EventManager<int> manager) =>
      Future<int>.value(value);
}

final class _NoopLogOutput extends LogOutput {
  const _NoopLogOutput();

  @override
  void writeEntry(LogEntry entry) {
    _sink += entry.name.length;
  }

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    _sink += entries.length;
  }

  @override
  Future<void> flush() async {}
}

final class _NoopConsoleOutput extends ConsoleOutput {
  _NoopConsoleOutput({super.formatter});

  @override
  void Function(String) get writeMessage => _consumeString;
}

void _consumeString(String value) {
  _sink += value.length;
}

Future<void> main() async {
  final results = <_BenchResult>[];

  // ==================== Raw Baselines ====================
  {
    var count = 0;
    void cb() => count++;
    results.add(
      _runSync('raw_single_callback', 2000000, (ops) {
        for (var i = 0; i < ops; i++) {
          cb();
        }
        _sink += count;
      }),
    );
  }
  {
    var count = 0;
    final list = <void Function()>[
      for (var i = 0; i < 8; i++) () => count++,
    ];
    results.add(
      _runSync('raw_list_8_callbacks', 500000, (ops) {
        for (var i = 0; i < ops; i++) {
          for (var j = 0; j < list.length; j++) {
            list[j]();
          }
        }
        _sink += count;
      }),
    );
  }
  {
    var count = 0;
    final map = <Object, void Function()>{
      for (var i = 0; i < 1000; i++) 'k$i': () => count++,
    };
    const key = 'k500';
    results.add(
      _runSync('raw_map_1000_keys_1_cb', 1000000, (ops) {
        for (var i = 0; i < ops; i++) {
          map[key]?.call();
        }
        _sink += count;
      }),
    );
  }

  // ==================== Controller & ValueController ====================
  {
    final c = Controller();
    var count = 0;
    c.addListener(() => count++);
    results.add(
      _runSync('controller_global_1', 1000000, (ops) {
        for (var i = 0; i < ops; i++) {
          c.notifyListeners();
        }
        _sink += count;
      }),
    );
    c.dispose();
  }
  {
    final c = Controller();
    var count = 0;
    for (var i = 0; i < 8; i++) {
      c.addListener(() => count++);
    }
    results.add(
      _runSync('controller_global_8', 500000, (ops) {
        for (var i = 0; i < ops; i++) {
          c.notifyListeners();
        }
        _sink += count;
      }),
    );
    c.dispose();
  }
  {
    final c = Controller();
    var count = 0;
    for (var i = 0; i < 1000; i++) {
      c.addListener(() => count++, key: 'k$i');
    }
    results.add(
      _runSync('controller_keyed_1000_1', 500000, (ops) {
        for (var i = 0; i < ops; i++) {
          c.notifyListeners(key: 'k500');
        }
        _sink += count;
      }),
    );
    c.dispose();
  }
  {
    final c = Controller();
    var count = 0;
    for (var i = 0; i < 1000; i++) {
      c.addListener(() => count++, key: 'k$i');
    }
    const multiKeys = <Object>['k10', 'k250', 'k500', 'k999'];
    results.add(
      _runSync('controller_keyed_1000_multi4', 200000, (ops) {
        for (var i = 0; i < ops; i++) {
          c.notifyListeners(key: multiKeys);
        }
        _sink += count;
      }),
    );
    c.dispose();
  }
  {
    final c = Controller();
    var count = 0;
    c.addPayloadListener((key, value) {
      if (value != null) count++;
    }, key: 'k1');
    results.add(
      _runSync('controller_payload_1', 500000, (ops) {
        for (var i = 0; i < ops; i++) {
          c.notifyListeners(key: 'k1', value: i);
        }
        _sink += count;
      }),
    );
    c.dispose();
  }
  {
    final c = Controller();
    var count = 0;
    c.addListener(
      () => count++,
      key: 'k1',
      predicate: (key, value) => value == 1,
    );
    results
      ..add(
        _runSync('controller_predicate_hit', 500000, (ops) {
          for (var i = 0; i < ops; i++) {
            c.notifyListeners(key: 'k1', value: 1);
          }
          _sink += count;
        }),
      )
      ..add(
        _runSync('controller_predicate_miss', 500000, (ops) {
          for (var i = 0; i < ops; i++) {
            c.notifyListeners(key: 'k1', value: 0);
          }
          _sink += count;
        }),
      );
    c.dispose();
  }
  {
    final vc = ValueController<int>(0);
    var count = 0;
    vc.addListener(() => count += vc.value);
    var next = 1;
    results
      ..add(
        _runSync('value_controller_notify', 500000, (ops) {
          for (var i = 0; i < ops; i++) {
            vc.update(next++);
          }
          _sink += count;
        }),
      )
      ..add(
        _runSync('value_controller_silent', 1000000, (ops) {
          for (var i = 0; i < ops; i++) {
            vc.update(next++, notify: false);
          }
          _sink += vc.value;
        }),
      );
    vc.dispose();
  }

  // ==================== EventManager ====================
  {
    final manager = EventManager<int>(maxBatchSize: 10000);
    results.add(
      _runSync('event_manager_sync_unlogged', 50000, (ops) {
        var acc = 0;
        for (var i = 0; i < ops; i++) {
          final res = manager.enqueue(_SyncEvent(i));
          if (res is int) acc += res;
        }
        _sink += acc;
      }),
    );
    await manager.disposeAsync();
  }
  {
    final logger = EventLogger<int>(
      maxHistorySize: 100,
      output: const _NoopLogOutput(),
    );
    final manager = EventManager<int>(logger: logger, maxBatchSize: 10000);
    results.add(
      _runSync('event_manager_sync_logged', 10000, (ops) {
        var acc = 0;
        for (var i = 0; i < ops; i++) {
          final res = manager.enqueue(_SyncEvent(i));
          if (res is int) acc += res;
        }
        _sink += acc;
      }),
    );
    await manager.disposeAsync();
    logger.dispose();
  }
  {
    final manager = EventManager<int>(maxBatchSize: 10000);
    results.add(
      await _runAsync('event_manager_async_unlogged', 10000, (ops) async {
        var acc = 0;
        for (var i = 0; i < ops; i++) {
          final res = await manager.enqueue(_AsyncEvent(i));
          if (res is int) acc += res;
        }
        _sink += acc;
      }),
    );
    await manager.disposeAsync();
  }
  {
    final manager = EventManager<int>(
      mode: const Concurrent(maxConcurrency: 4),
      maxBatchSize: 10000,
      turnScheduler: _microtaskTurn,
    );
    results.add(
      await _runAsync('event_manager_concurrent_4', 10000, (ops) async {
        var acc = 0;
        const chunk = 64;
        for (var base = 0; base < ops; base += chunk) {
          final end = base + chunk < ops ? base + chunk : ops;
          final futures = <Future<Object?>>[];
          for (var i = base; i < end; i++) {
            final res = manager.enqueue(_AsyncEvent(i));
            if (res is Future<Object?>) {
              futures.add(res);
            } else if (res is int) {
              acc += res;
            }
          }
          if (futures.isNotEmpty) {
            final values = await Future.wait(futures);
            for (final v in values) {
              if (v is int) acc += v;
            }
          }
        }
        _sink += acc;
      }),
    );
    await manager.disposeAsync();
  }

  // ==================== MemoizationCache ====================
  {
    final cache = MemoizationCache<int, int>();
    for (var i = 0; i < 256; i++) {
      await cache.run(i, () => i + 1);
    }
    results.add(
      _runSync('memo_cache_lru_hit', 500000, (ops) {
        var acc = 0;
        for (var i = 0; i < ops; i++) {
          acc += cache.getValue(i & 255) ?? 0;
        }
        _sink += acc;
      }),
    );
    cache.dispose();
  }
  {
    final cache = MemoizationCache<int, int>();
    for (var i = 0; i < 256; i++) {
      await cache.run(i, () => i + 1, ttl: const Duration(hours: 1));
    }
    results.add(
      _runSync('memo_cache_lru_hit_ttl', 500000, (ops) {
        var acc = 0;
        for (var i = 0; i < ops; i++) {
          acc += cache.getValue(i & 255) ?? 0;
        }
        _sink += acc;
      }),
    );
    cache.dispose();
  }
  {
    final cache = MemoizationCache<int, int>();
    for (var i = 0; i < 256; i++) {
      await cache.run(i, () => i + 1);
    }
    var nextKey = 256;
    results.add(
      await _runAsync('memo_cache_lru_miss_evict', 20000, (ops) async {
        var acc = 0;
        for (var i = 0; i < ops; i++) {
          acc += await cache.run(nextKey++, () => 1);
        }
        _sink += acc;
      }),
    );
    cache.dispose();
  }

  // ==================== MZLogger / JsonOutput / AsyncLogger ====================
  {
    final logger = MZLogger(
      minimumLevel: LogLevel.warning,
      output: const _NoopLogOutput(),
    );
    results.add(
      _runSync('logger_filtered_out', 2000000, (ops) {
        var logged = 0;
        for (var i = 0; i < ops; i++) {
          if (logger.debug('Filtered debug message')) logged++;
        }
        _sink += logged;
      }),
    );
    logger.dispose();
  }
  {
    final output = _NoopConsoleOutput(
      formatter: LogFormatter(
        frameLength: 80,
        autoDetectWidth: false,
        enableColors: false,
      ),
    );
    final logger = MZLogger(output: output);
    final entry = LogEntry(
      name: 'HTTP',
      level: LogLevel.info,
      timestamp: DateTime.utc(2026, 6, 15, 12, 30, 45, 123),
      message: 'GET /api/v1/items completed successfully',
      duration: const Duration(milliseconds: 12),
    );
    results.add(
      _runSync('logger_console_format', 100000, (ops) {
        var logged = 0;
        for (var i = 0; i < ops; i++) {
          if (logger.logEntry(entry)) logged++;
        }
        _sink += logged;
      }),
    );
    logger.dispose();
  }
  {
    const output = JsonOutput(prettyPrint: false, writer: _consumeString);
    final logger = MZLogger(output: output);
    final entry = LogEntry(
      id: 'req-42',
      name: 'HTTP',
      level: LogLevel.info,
      timestamp: DateTime.utc(2026, 6, 15, 12, 30, 45, 123),
      message: 'GET /api/v1/items "ok"',
      duration: const Duration(milliseconds: 12),
      metadata: const <String, dynamic>{
        'method': 'GET',
        'status': 200,
        'cached': false,
        'userId': 'user_123',
      },
    );
    results.add(
      _runSync('logger_json_format', 100000, (ops) {
        var logged = 0;
        for (var i = 0; i < ops; i++) {
          if (logger.logEntry(entry)) logged++;
        }
        _sink += logged;
      }),
    );
    logger.dispose();
  }
  {
    final entry = LogEntry(
      name: 'Async',
      level: LogLevel.info,
      timestamp: DateTime.utc(2026, 6, 15, 12, 30, 45),
      message: 'Queued entry',
    );
    results.add(
      await _runAsync('async_logger_enqueue_deliver', 20000, (ops) async {
        final logger = AsyncLogger(
          output: const _NoopLogOutput(),
          turnScheduler: _microtaskTurn,
        );
        for (var i = 0; i < ops; i++) {
          logger.logEntry(entry);
        }
        await logger.close();
      }),
    );
  }

  // ==================== Debouncer & Throttler ====================
  {
    const delay = Duration(hours: 1);
    void noop() => _sink++;
    results.add(
      _runSync('debouncer_static_retrigger', 100000, (ops) {
        for (var i = 0; i < ops; i++) {
          Debouncer.debounce('bench', delay, noop);
        }
        Debouncer.cancel('bench');
      }),
    );
  }
  {
    const delay = Duration(hours: 1);
    void noop() => _sink++;
    final debouncer = Debouncer(delay);
    results.add(
      _runSync('debouncer_instance_retrigger', 100000, (ops) {
        for (var i = 0; i < ops; i++) {
          debouncer(noop);
        }
        debouncer.cancelPending();
      }),
    );
    debouncer.dispose();
  }
  {
    const interval = Duration(hours: 1);
    void noop() => _sink++;
    results.add(
      _runSync('throttler_static_coalesce', 500000, (ops) {
        Throttler.throttle('bench', interval, noop);
        for (var i = 0; i < ops; i++) {
          Throttler.throttle('bench', interval, noop);
        }
        Throttler.cancel('bench');
      }),
    );
  }
  {
    const interval = Duration(hours: 1);
    void noop() => _sink++;
    final throttler = Throttler(interval);
    results.add(
      _runSync('throttler_instance_coalesce', 500000, (ops) {
        throttler(noop);
        for (var i = 0; i < ops; i++) {
          throttler(noop);
        }
        throttler.cancelPending();
      }),
    );
    throttler.dispose();
  }

  // ==================== DisposalScope & UndoHistoryStore ====================
  {
    void noop() => _sink++;
    results.add(
      await _runAsync('disposal_scope_register_dispose', 20000, (ops) async {
        for (var i = 0; i < ops; i++) {
          final scope = DisposalScope()
            ..add(noop)
            ..add(noop)
            ..add(noop)
            ..add(noop);
          await scope.dispose();
        }
      }),
    );
  }
  {
    final store = UndoHistoryStore<int>();
    void noop(int entry) => _sink += entry;
    results.add(
      await _runAsync('undo_history_record_undo_redo', 20000, (ops) async {
        for (var i = 0; i < ops; i++) {
          store.record(i);
          await store.undo(noop);
          await store.redo(noop);
        }
      }),
    );
    store.dispose();
  }

  // Standalone benchmark output.
  // ignore: avoid_print
  print('Benchmark                          ns/op          ops/s');
  // Standalone benchmark output.
  // ignore: avoid_print
  print('-------------------------------------------------------');
  for (final r in results) {
    final name = r.name.padRight(32);
    final ns = r.nsPerOp.toStringAsFixed(1).padLeft(8);
    final ops = _formatOps(r.opsPerSec).padLeft(14);
    // Standalone benchmark output.
    // ignore: avoid_print
    print('$name $ns $ops');
  }
  // Standalone benchmark output.
  // ignore: avoid_print
  print('sink=$_sink');
}

String _formatOps(double ops) {
  if (ops >= 1e9) return '${(ops / 1e9).toStringAsFixed(2)}B';
  if (ops >= 1e6) return '${(ops / 1e6).toStringAsFixed(2)}M';
  if (ops >= 1e3) return '${(ops / 1e3).toStringAsFixed(1)}K';
  return ops.toStringAsFixed(0);
}
