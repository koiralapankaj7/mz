import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _Owner {
  _Owner({required this.legacy});
  final bool legacy;
  final MemoizationCache<String, int> _cache = MemoizationCache();

  Future<int> run(
    String key,
    Future<int> Function() action, {
    bool forceRefresh = false,
    bool cacheErrors = false,
  }) => legacy
      ? Memoizer.run(
          key,
          action,
          forceRefresh: forceRefresh,
          cacheErrors: cacheErrors,
        )
      : _cache.run(
          key,
          action,
          forceRefresh: forceRefresh,
          cacheErrors: cacheErrors,
        );

  int get count => legacy ? Memoizer.count() : _cache.count;
  int? value(String key) =>
      legacy ? Memoizer.getValue<int>(key) : _cache.getValue(key);
  void dispose() {
    _cache.dispose();
    if (legacy) Memoizer.clearAll();
  }
}

Future<int> _rejectRegistration(
  Future<int> Function() action,
  Object error,
  StackTrace stack,
) => runZoned(
  action,
  zoneSpecification: ZoneSpecification(
    registerBinaryCallback: <R, T1, T2>(_, _, _, _) =>
        Error.throwWithStackTrace(error, stack),
  ),
);

Future<(Object, StackTrace)> _capture(Future<int> action) => action.then(
  (_) => throw StateError('Expected registration failure'),
  onError: (Object error, StackTrace stack) => (error, stack),
);

void main() {
  for (final legacy in [false, true]) {
    for (final cacheErrors in [false, true]) {
      test(
        'shared rejection rolls back, legacy: $legacy, cache: $cacheErrors',
        () async {
          final owner = _Owner(legacy: legacy);
          addTearDown(owner.dispose);
          final source = Completer<int>();
          final error = Exception('registration');
          final stack = StackTrace.fromString('source-registration-stack');
          Future<int>? joined;
          final result = _rejectRegistration(
            () => owner.run('key', () {
              joined = owner.run('key', () => source.future);
              return source.future;
            }, cacheErrors: cacheErrors),
            error,
            stack,
          );
          expect(result, same(joined));
          final (reported, reportedStack) = await _capture(result);
          expect(reported, same(error));
          expect(
            reportedStack.toString(),
            contains('source-registration-stack'),
          );
          expect(owner.count, 0);
          expect(await owner.run('key', () async => 99), 99);
          final observed = source.future.then<void>((_) {});
          source.complete(42);
          await observed;
          await Future<void>.delayed(Duration.zero);
          expect(owner.value('key'), 99);
        },
      );
    }

    test('caller-owned late error remains separate, legacy: $legacy', () async {
      final owner = _Owner(legacy: legacy);
      addTearDown(owner.dispose);
      final source = Completer<int>();
      final registration = Exception('registration');
      final result = _rejectRegistration(
        () => owner.run('key', () => source.future),
        registration,
        StackTrace.fromString('registration-stack'),
      );
      expect((await _capture(result)).$1, same(registration));
      final lateError = Exception('caller work');
      final callerObserved = _capture(source.future);
      source.completeError(lateError);
      expect((await callerObserved).$1, same(lateError));
      await Future<void>.delayed(Duration.zero);
      expect(owner.count, 0);
    });

    test(
      'registration rollback preserves another entry, legacy: $legacy',
      () async {
        final owner = _Owner(legacy: legacy);
        addTearDown(owner.dispose);
        final sibling = Completer<int>();
        final siblingResult = owner.run('sibling', () => sibling.future);
        final source = Completer<int>();
        final error = Exception('registration');
        final result = _rejectRegistration(
          () => owner.run('key', () => source.future),
          error,
          StackTrace.fromString('registration-stack'),
        );
        expect((await _capture(result)).$1, same(error));
        expect(owner.count, 1);
        sibling.complete(7);
        expect(await siblingResult, 7);
        final observed = source.future.then<void>((_) {});
        source.complete(42);
        await observed;
        expect(owner.value('sibling'), 7);
      },
    );

    test(
      'registration rollback preserves reentrant replacement: $legacy',
      () async {
        final owner = _Owner(legacy: legacy);
        addTearDown(owner.dispose);
        final source = Completer<int>();
        final replacementSource = Completer<int>();
        Future<int>? replacement;
        final error = Exception('registration');
        final result = _rejectRegistration(
          () => owner.run('key', () {
            replacement = Zone.root.run(
              () => owner.run(
                'key',
                () => replacementSource.future,
                forceRefresh: true,
              ),
            );
            return source.future;
          }),
          error,
          StackTrace.fromString('registration-stack'),
        );
        expect((await _capture(result)).$1, same(error));
        expect(owner.count, 1);
        replacementSource.complete(99);
        expect(await replacement, 99);
        final observed = source.future.then<void>((_) {});
        source.complete(42);
        await observed;
        await Future<void>.delayed(Duration.zero);
        expect(owner.value('key'), 99);
      },
    );
  }
}
