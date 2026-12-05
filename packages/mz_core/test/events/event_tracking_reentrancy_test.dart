import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class QuietOutput extends LogOutput {
  @override
  void writeEntry(LogEntry entry) {}
  @override
  Future<void> flush() async {}
}

class TestEvent extends BaseEvent<void> {
  @override
  void buildAction(EventManager<void> manager) {}
}

class TrackingProbe extends EventLogger<void> {
  TrackingProbe({super.maxHistorySize}) : super(output: QuietOutput());
  void Function()? onCancel;
  int attached = 0;
  int rendered = 0;
  void Function()? onObserve;
  void Function()? onClassify;
  @override
  bool eventStateIsTerminal(EventState state) {
    final hook = onClassify;
    onClassify = null;
    hook?.call();
    return super.eventStateIsTerminal(state);
  }

  @override
  void logEventState(BaseEvent<void> event, EventState state) {
    rendered++;
  }

  @override
  void Function() observeEvent(BaseEvent<void> event, StateListener listener) {
    attached++;
    final cancel = super.observeEvent(event, listener);
    final hook = onObserve;
    onObserve = null;
    hook?.call();
    return () {
      cancel();
      final hook = onCancel;
      onCancel = null;
      hook?.call();
    };
  }
}

void main() {
  test('same-event reentry retains only the latest subscription', () {
    final logger = TrackingProbe(maxHistorySize: 4);
    addTearDown(logger.dispose);
    final event = TestEvent();
    logger
      ..addEvent(event)
      ..onCancel = () {
        logger.addEvent(event);
      }
      ..addEvent(event);
    expect(event.stateController.listenerCount, 1);
    logger.dispose();
    expect(event.stateController.listenerCount, 0);
  });
  test('eviction reentry keeps history within its limit', () {
    final logger = TrackingProbe(maxHistorySize: 1);
    addTearDown(logger.dispose);
    final first = TestEvent();
    final outer = TestEvent();
    final inner = TestEvent();
    logger
      ..addEvent(first)
      ..onCancel = () {
        logger.addEvent(inner);
      }
      ..addEvent(outer);
    expect(logger.events, [inner]);
    expect(logger.trackedEventCount, 1);
    expect(
      (
        outer.stateController.listenerCount,
        inner.stateController.listenerCount,
      ),
      (0, 1),
    );
  });
  test('unrelated reentry keeps admission order when capacity permits', () {
    final logger = TrackingProbe(maxHistorySize: 2);
    addTearDown(logger.dispose);
    final first = TestEvent();
    final second = TestEvent();
    final outer = TestEvent();
    final inner = TestEvent();
    logger
      ..addEvent(first)
      ..addEvent(second)
      ..onCancel = () {
        expect(logger.eventCount, 2);
        logger.addEvent(inner);
        expect(logger.eventCount, 2);
      }
      ..addEvent(outer);
    expect(logger.events, [outer, inner]);
    expect(logger.trackedEventCount, 2);
    expect(
      (
        first.stateController.listenerCount,
        second.stateController.listenerCount,
      ),
      (0, 0),
    );
    expect(
      (
        outer.stateController.listenerCount,
        inner.stateController.listenerCount,
      ),
      (1, 1),
    );
  });
  for (final closing in [false, true]) {
    test(
      'detach ${closing ? 'dispose' : 'clear'} stops pending observation',
      () {
        final logger = TrackingProbe(maxHistorySize: 2);
        addTearDown(logger.dispose);
        final event = TestEvent();
        logger
          ..addEvent(event)
          ..onCancel = closing ? logger.dispose : logger.clear
          ..addEvent(event);
        expect(
          (logger.eventCount, logger.trackedEventCount, logger.attached),
          (0, 0, 1),
        );
        expect(event.stateController.listenerCount, 0);
      },
    );
  }
  test('observe-hook reentry releases the returned stale cancellation', () {
    final logger = TrackingProbe(maxHistorySize: 2);
    addTearDown(logger.dispose);
    final event = TestEvent();
    logger
      ..onObserve = () {
        logger.addEvent(event);
      }
      ..addEvent(event);
    expect(event.stateController.listenerCount, 1);
    expect(logger.trackedEventCount, 1);
    logger.dispose();
    expect(event.stateController.listenerCount, 0);
  });
  test('classifier reentry prevents rendering for retired admission', () {
    final logger = TrackingProbe(maxHistorySize: 2);
    addTearDown(logger.dispose);
    final event = TestEvent();
    logger
      ..addEvent(event)
      ..onClassify = () => logger.addEvent(event);
    event.stateController.value = EventState.queue();
    expect(logger.rendered, 0);
    expect(logger.trackedEventCount, 1);
    event.stateController.value = EventState.start();
    expect(logger.rendered, 1);
  });
  test('detach failure releases pending admission without attaching it', () {
    final logger = TrackingProbe(maxHistorySize: 2);
    addTearDown(logger.dispose);
    final event = TestEvent();
    final failure = StateError('detach');
    logger
      ..addEvent(event)
      ..onCancel = () => throw failure;
    expect(() => logger.addEvent(event), throwsA(same(failure)));
    expect(logger.trackedEventCount, 0);
    expect(event.stateController.listenerCount, 0);
    expect(logger.attached, 1);
  });
}
