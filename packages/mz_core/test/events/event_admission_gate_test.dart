import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:mz_core/src/events/event_admission_gate.dart';
import 'package:mz_core/src/events/event_queue_pump.dart';
import 'package:test/test.dart';

class _Work implements EventQueueWork {
  _Work({this.onCancel, this.onMembership});
  final void Function()? onCancel;
  final void Function()? onMembership;
  bool queued = false;
  int cancellations = 0;
  @override
  bool get isPaused => false;
  @override
  int get priority => 0;
  @override
  void setQueued({required bool value}) {
    queued = value;
    if (!value) onMembership?.call();
  }

  @override
  FutureOr<Object?> execute() => null;
  @override
  void cancelQueued(Object? reason) {
    cancellations++;
    onCancel?.call();
  }
}

EventAdmissionGate<_Work> _gate(
  EventQueuePump<_Work> pump,
  OverflowPolicy policy, {
  int? limit = 1,
}) => EventAdmissionGate(
  pump: pump,
  maxQueueSize: limit,
  overflowPolicy: policy,
  overflowError: (candidate, count, maximum) =>
      StateError('overflow $count/$maximum'),
);

void main() {
  for (final policy in OverflowPolicy.values) {
    test('reservations count toward capacity for ${policy.name}', () {
      final pump = EventQueuePump<_Work>();
      addTearDown(pump.close);
      final gate = _gate(pump, policy);
      expect(gate.acquire(Object()), isTrue);
      if (policy == OverflowPolicy.error) {
        expect(() => gate.acquire(Object()), throwsStateError);
      } else {
        expect(gate.acquire(Object()), isFalse);
      }
      expect(gate.pendingCount, 1);
      gate.release();
      expect(gate.reservationCount, 0);
      expect(gate.acquire(Object()), isTrue);
      gate.release();
    });
  }

  test('drop oldest reserves before cancellation callbacks reenter', () {
    final pump = EventQueuePump<_Work>();
    addTearDown(pump.close);
    final gate = _gate(pump, OverflowPolicy.dropOldest);
    var nestedAccepted = true;
    final oldest = _Work(
      onCancel: () => nestedAccepted = gate.acquire(Object()),
    );
    pump.add(oldest);
    expect(gate.acquire(Object()), isTrue);
    expect(nestedAccepted, isFalse);
    expect(oldest.cancellations, 1);
    expect(oldest.queued, isFalse);
    pump.add(_Work());
    gate.release();
    expect(gate.pendingCount, 1);
  });

  test(
    'drop oldest attempts cancellation after membership callback failure',
    () {
      final pump = EventQueuePump<_Work>();
      addTearDown(pump.close);
      final failure = StateError('membership');
      final oldest = _Work(
        onMembership: () => throw failure,
        onCancel: () => throw StateError('cancel'),
      );
      pump.add(oldest);
      final gate = _gate(pump, OverflowPolicy.dropOldest);
      expect(() => gate.acquire(Object()), throwsA(same(failure)));
      expect(oldest.cancellations, 1);
      expect(gate.reservationCount, 0);
      expect(pump.queue, isEmpty);
    },
  );

  test('closing during eviction rejects the incoming admission', () {
    final pump = EventQueuePump<_Work>();
    final gate = _gate(pump, OverflowPolicy.dropOldest);
    pump.add(_Work(onCancel: pump.close));
    expect(gate.acquire(Object()), isFalse);
    expect(gate.reservationCount, 0);
  });

  test('runtime validation and reservation release reject invalid use', () {
    final pump = EventQueuePump<_Work>();
    addTearDown(pump.close);
    expect(
      () => _gate(pump, OverflowPolicy.dropNewest, limit: 0),
      throwsArgumentError,
    );
    final gate = _gate(pump, OverflowPolicy.dropNewest);
    expect(gate.release, throwsStateError);
  });
}
