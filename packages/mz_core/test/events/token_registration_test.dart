import 'package:mz_core/mz_core.dart';
import 'package:mz_core/src/events/event_ownership.dart';
import 'package:test/test.dart';

class _Token extends EventToken {
  void Function()? beforeAdd;
  void Function()? afterAdd;
  StateError? addFailure;
  StateError? removeFailure;
  final callbacks = <void Function()>[];

  @override
  void addStateListener(void Function() callback) {
    beforeAdd?.call();
    callbacks.add(callback);
    super.addStateListener(callback);
    afterAdd?.call();
    if (addFailure case final failure?) throw failure;
  }

  @override
  void removeStateListener(void Function() callback) {
    if (removeFailure case final failure?) throw failure;
    callbacks.remove(callback);
    super.removeStateListener(callback);
  }
}

void main() {
  for (final cleanupFails in [false, true]) {
    test(
      'failed registration rolls back and disables callbacks: $cleanupFails',
      () {
        final failure = StateError('add');
        final token = _Token()
          ..addFailure = failure
          ..removeFailure = cleanupFails ? StateError('remove') : null;
        var changed = 0;
        final cancelled = <Object>[];
        final owner = EventOwnership<Object>(
          onCancelled: cancelled.add,
          onChanged: () => changed++,
        );
        final item = Object();
        expect(() => owner.attach(item, token), throwsA(same(failure)));
        expect(owner.admissionCount, 0);
        expect(owner.tokenCount, 0);
        token
          ..pause()
          ..cancel();
        expect(changed, 0);
        expect(cancelled, isEmpty);
        expect(token.callbacks.length, cleanupFails ? 1 : 0);
        token
          ..addFailure = null
          ..removeFailure = null;
        owner
          ..attach(item, token)
          ..close((_) {});
        expect(owner.admissionCount, 0);
        expect(owner.tokenCount, 0);
      },
    );

    test('released callback is inert after removal failure: $cleanupFails', () {
      final token = _Token()..removeFailure = StateError('remove');
      var changed = 0;
      final owner = EventOwnership<Object>(
        onCancelled: (_) => fail('Released admission'),
        onChanged: () => changed++,
      );
      final item = Object();
      owner.attach(item, token);
      final release = cleanupFails
          ? () => owner.close((_) {})
          : () => owner.detach(item);
      expect(release, throwsStateError);
      expect(owner.admissionCount, 0);
      expect(owner.tokenCount, 0);
      token
        ..pause()
        ..cancel();
      expect(changed, 0);
    });
  }

  for (final beforeAdd in [false, true]) {
    test('close during registration removes the listener: $beforeAdd', () {
      final token = _Token();
      final cancelled = <Object>[];
      final owner = EventOwnership<Object>(
        onCancelled: (_) {},
        onChanged: () => fail('Closed owner notified'),
      );
      void close() => owner.close(cancelled.add);
      if (beforeAdd) {
        token.beforeAdd = close;
      } else {
        token.afterAdd = close;
      }
      final item = Object();
      owner.attach(item, token);
      expect(cancelled, [same(item)]);
      expect(owner.admissionCount, 0);
      expect(owner.tokenCount, 0);
      expect(token.callbacks, isEmpty);
      token.pause();
      expect(() => owner.attach(Object(), token), throwsStateError);
    });
  }

  test('reentrant replacement retains its own group and callback', () {
    final token = _Token();
    final first = Object();
    final replacement = Object();
    final cancelled = <Object>[];
    final owner = EventOwnership<Object>(
      onCancelled: cancelled.add,
      onChanged: () {},
    );
    token.afterAdd = () {
      token.afterAdd = null;
      owner
        ..detach(first)
        ..attach(replacement, token);
    };
    owner.attach(first, token);
    expect(owner.admissions, [same(replacement)]);
    expect(owner.tokenCount, 1);
    expect(token.callbacks.length, 1);
    token.cancel();
    expect(cancelled, [same(replacement)]);
    owner.close((_) {});
    expect(token.callbacks, isEmpty);
  });

  test('uncommitted same-token registration rejects nested attachment', () {
    final token = _Token();
    final owner = EventOwnership<Object>(onCancelled: (_) {}, onChanged: () {});
    token.afterAdd = () => owner.attach(Object(), token);
    expect(() => owner.attach(Object(), token), throwsStateError);
    expect(owner.admissionCount, 0);
    expect(owner.tokenCount, 0);
    expect(token.callbacks, isEmpty);
  });

  test('state change during registration observes the original admission', () {
    final token = _Token();
    final cancelled = <Object>[];
    var changed = 0;
    final owner = EventOwnership<Object>(
      onCancelled: cancelled.add,
      onChanged: () => changed++,
    );
    token.afterAdd = token.cancel;
    final item = Object();
    owner.attach(item, token);
    expect(cancelled, [same(item)]);
    expect(changed, 1);
    owner.close((_) {});
    expect(token.callbacks, isEmpty);
  });

  test('failed old registration cannot remove a reentrant replacement', () {
    final token = _Token();
    final first = Object();
    final replacement = Object();
    final failure = StateError('outer registration');
    final cancelled = <Object>[];
    final owner = EventOwnership<Object>(
      onCancelled: cancelled.add,
      onChanged: () {},
    );
    token.afterAdd = () {
      token.afterAdd = null;
      owner
        ..detach(first)
        ..attach(replacement, token);
      token.addFailure = failure;
    };
    expect(() => owner.attach(first, token), throwsA(same(failure)));
    expect(owner.admissions, [same(replacement)]);
    expect(owner.tokenCount, 1);
    expect(token.callbacks.length, 1);
    token.cancel();
    expect(cancelled, [same(replacement)]);
    owner.close((_) {});
    expect(token.callbacks, isEmpty);
  });
}
