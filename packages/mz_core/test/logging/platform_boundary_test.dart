import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:mz_core/src/logging/log_terminal_stub.dart'
    if (dart.library.io) 'package:mz_core/src/logging/log_terminal_io.dart'
    as terminal;
import 'package:test/test.dart';

void main() {
  test(
    'scheduled turn is asynchronous and cancellation is idempotent',
    () async {
      var delivered = false;
      final cancel = scheduleEventTurn(() => delivered = true);
      expect(delivered, isFalse);
      cancel();
      cancel();
      final completed = Completer<void>();
      scheduleEventTurn(completed.complete);
      await completed.future;
      expect(delivered, isFalse);
      cancel();
    },
  );

  test(
    'FIFO ignores cancelled turns and yields to queued microtasks',
    () async {
      final events = <String>[];
      final completed = Completer<void>();
      scheduleEventTurn(() {
        events.add('first');
        scheduleMicrotask(() => events.add('microtask'));
        scheduleEventTurn(() {
          events.add('nested');
          completed.complete();
        });
      });
      scheduleEventTurn(() => events.add('cancelled'))();
      scheduleEventTurn(() => events.add('second'));
      await completed.future;
      expect(events, ['first', 'microtask', 'second', 'nested']);
    },
  );

  test(
    'each turn executes and reports errors in its originating zone',
    () async {
      final events = <Object?>[];
      final errors = <Object>[];
      final failure = StateError('scheduled failure');
      final completed = Completer<void>();
      runZonedGuarded(
        () {
          scheduleEventTurn(() {
            events.add(Zone.current[#owner]);
            throw failure;
          });
        },
        (error, stack) {
          errors.add(error);
          expect(stack.toString(), isNotEmpty);
        },
        zoneValues: {#owner: 'first'},
      );
      runZonedGuarded(
        () {
          scheduleEventTurn(() {
            events.add(Zone.current[#owner]);
            completed.complete();
          });
        },
        (error, _) => errors.add(error),
        zoneValues: {#owner: 'second'},
      );
      await completed.future;
      expect(events, ['first', 'second']);
      expect(errors, [same(failure)]);
    },
  );

  test('formatter overrides isolate terminal decisions from the host', () {
    expect(
      LogFormatter.detectTerminalWidthFrom(
        hasTerminal: () => false,
        terminalColumns: () => 120,
      ),
      80,
    );
    expect(
      LogFormatter.detectTerminalWidthFrom(
        hasTerminal: () => true,
        terminalColumns: () => 20,
      ),
      40,
    );
    expect(
      LogFormatter.detectTerminalWidthFrom(
        hasTerminal: () => true,
        terminalColumns: () => 500,
      ),
      200,
    );
    expect(
      LogFormatter.detectColorSupportFrom(
        hasNoColor: () => true,
        hasTerminal: () => true,
        supportsAnsiEscapes: () => true,
      ),
      isFalse,
    );
    expect(
      LogFormatter.detectColorSupportFrom(
        hasNoColor: () => false,
        hasTerminal: () => true,
        supportsAnsiEscapes: () => true,
      ),
      isTrue,
    );
    expect(
      LogFormatter.detectColorSupportFrom(
        hasNoColor: () => false,
        hasTerminal: () => false,
        supportsAnsiEscapes: () => true,
      ),
      isFalse,
    );
  });

  test('browser terminal defaults are plain and deterministic', () {
    expect(terminal.hasTerminal, isFalse);
    expect(terminal.columns, 80);
    expect(terminal.supportsAnsi, isFalse);
    expect(terminal.hasNoColor, isFalse);
  }, testOn: 'browser');
}
