import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void main() {
  test(
    'state observers deduplicate and remove independently',
    () {
      final token = EventToken();
      var otherCalls = 0;
      var calls = 0;
      void observer() => calls++;
      void other() => otherCalls++;
      token
        ..addStateListener(other)
        ..addStateListener(observer)
        ..addStateListener(observer)
        ..pause();
      expect(calls, 1);
      token
        ..removeStateListener(observer)
        ..resume();
      expect(calls, 1);
      expect(otherCalls, 2);
    },
  );

  test('observer mutation affects later delivery without skipping cleanup', () {
    final token = EventToken();
    final delivered = <String>[];
    void removed() => delivered.add('removed');
    void added() => delivered.add('added');
    void first() {
      delivered.add('first');
      token
        ..removeStateListener(removed)
        ..addStateListener(added);
    }

    token
      ..addStateListener(first)
      ..addStateListener(removed)
      ..pause();
    expect(delivered, ['first']);
    token.resume();
    expect(delivered, ['first', 'first', 'added']);
  });

  test(
    'observer errors do not prevent remaining cancellation observers',
    () async {
      final token = EventToken();
      final firstError = StateError('caller observer');
      var delivered = 0;
      token
        ..addStateListener(() => throw firstError)
        ..addStateListener(() => throw StateError('state observer'))
        ..addStateListener(() => delivered++);
      final cancellation = token.whenCancel;
      expect(() => token.cancel(reason: 'cancel'), throwsA(same(firstError)));
      expect(delivered, 1);
      expect((await cancellation).reason, 'cancel');
      expect(token.isCancelled, isTrue);
    },
  );
}
