import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class RecordingOutput extends LogOutput {
  final delivered = <String>[];
  @override
  void writeEntry(LogEntry entry) => delivered.add(entry.name);
  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) =>
      delivered.addAll(entries.map((entry) => entry.name));
  @override
  Future<void> flush() async {}
}

class RenderEvent extends BaseEvent<void> {
  void Function()? get onName =>
      getProperty('test-name-hook') as void Function()?;
  set onName(void Function()? hook) => addProperty('test-name-hook', hook);
  @override
  String get name {
    final hook = onName;
    onName = null;
    hook?.call();
    return 'render';
  }

  @override
  void buildAction(EventManager<void> manager) {}
}

class RenderLogger extends EventLogger<void> {
  RenderLogger({required super.output}) : super(maxHistorySize: 4);
  void Function()? onRender;
  void Function()? beforeStart;
  void Function()? afterStart;
  StateListener? lastListener;
  void deliver(EventState state) => lastListener!(state);
  @override
  void Function() observeEvent(BaseEvent<void> event, StateListener listener) {
    lastListener = listener;
    return super.observeEvent(event, listener);
  }

  @override
  void startGroup(LogGroup group) {
    final before = beforeStart;
    beforeStart = null;
    before?.call();
    super.startGroup(group);
    final after = afterStart;
    afterStart = null;
    after?.call();
  }

  @override
  void logEventState(BaseEvent<void> event, EventState state) {
    final hook = onRender;
    onRender = null;
    hook?.call();
    super.logEventState(event, state);
  }
}

void main() {
  for (final getter in [false, true]) {
    test(
      '${getter ? 'getter' : 'render hook'} cannot render into replacement',
      () {
        final output = RecordingOutput();
        final logger = RenderLogger(output: output);
        addTearDown(logger.dispose);
        final event = RenderEvent();
        logger.addEvent(event);
        var retiredGetterCalls = 0;
        if (getter) {
          event.onName = () => logger.addEvent(event);
        } else {
          logger.onRender = () {
            logger.addEvent(event);
            event.onName = () => retiredGetterCalls++;
          };
        }
        event.stateController.value = EventState.queue();
        expect(retiredGetterCalls, 0);
        expect(logger.bufferedEntryCount, 0);
        expect(logger.activeGroupCount, 0);
        event.stateController.value = EventState.start();
        event.stateController.value = EventState.complete();
        expect(output.delivered, ['Started', 'Completed']);
      },
    );
  }
  for (final closing in [false, true]) {
    test('render ${closing ? 'dispose' : 'clear'} skips retired state', () {
      final output = RecordingOutput();
      final logger = RenderLogger(output: output);
      addTearDown(logger.dispose);
      final event = RenderEvent();
      logger
        ..addEvent(event)
        ..onRender = closing ? logger.dispose : logger.clear
        ..deliver(EventState.queue());
      expect((logger.activeGroupCount, logger.bufferedEntryCount), (0, 0));
      expect(output.delivered, isEmpty);
    });
  }
  test('nested same-event delivery restores retired outer context', () {
    final output = RecordingOutput();
    final logger = RenderLogger(output: output);
    addTearDown(logger.dispose);
    final event = RenderEvent();
    logger
      ..addEvent(event)
      ..onRender = () {
        logger.addEvent(event);
        event.stateController.value = EventState.start();
      };
    event.stateController.value = EventState.queue();
    expect(logger.bufferedEntryCount, 1);
    event.stateController.value = EventState.complete();
    expect(output.delivered, ['Started', 'Completed']);
  });
  test('nested unrelated delivery preserves both owned groups', () {
    final output = RecordingOutput();
    final logger = RenderLogger(output: output);
    addTearDown(logger.dispose);
    final outer = RenderEvent();
    final inner = RenderEvent();
    logger
      ..addEvent(outer)
      ..onRender = () {
        logger.addEvent(inner);
        inner.stateController.value = EventState.start();
      };
    outer.stateController.value = EventState.queue();
    expect((logger.activeGroupCount, logger.bufferedEntryCount), (2, 2));
    inner.stateController.value = EventState.complete();
    outer.stateController.value = EventState.complete();
    expect(output.delivered, ['Started', 'Completed', 'Queued', 'Completed']);
  });
  test('group-start reentry cannot leave an orphan group', () {
    final output = RecordingOutput();
    final logger = RenderLogger(output: output);
    addTearDown(logger.dispose);
    final event = RenderEvent();
    logger
      ..addEvent(event)
      ..beforeStart = () => logger.addEvent(event);
    event.stateController.value = EventState.queue();
    expect((logger.activeGroupCount, logger.bufferedEntryCount), (0, 0));
    event.stateController.value = EventState.start();
    event.stateController.value = EventState.complete();
    expect(output.delivered, ['Started', 'Completed']);
  });
  test('partial group-start failure discards owned group before rethrow', () {
    final output = RecordingOutput();
    final logger = RenderLogger(output: output);
    addTearDown(logger.dispose);
    final event = RenderEvent();
    final failure = StateError('group start');
    logger
      ..addEvent(event)
      ..afterStart = () => throw failure;
    expect(
      () => logger.deliver(EventState.queue()),
      throwsA(same(failure)),
    );
    expect((logger.activeGroupCount, logger.bufferedEntryCount), (0, 0));
    logger
      ..deliver(EventState.start())
      ..deliver(EventState.complete());
    expect(output.delivered, ['Started', 'Completed']);
  });
  test('failed rendering restores context for later fresh admission', () {
    final output = RecordingOutput();
    final logger = RenderLogger(output: output);
    addTearDown(logger.dispose);
    final event = RenderEvent();
    final failure = StateError('render');
    logger
      ..addEvent(event)
      ..onRender = () {
        logger.addEvent(event);
        throw failure;
      };
    final oldListener = logger.lastListener!;
    expect(() => oldListener(EventState.queue()), throwsA(same(failure)));
    logger
      ..deliver(EventState.start())
      ..deliver(EventState.complete());
    expect(output.delivered, ['Started', 'Completed']);
  });
}
