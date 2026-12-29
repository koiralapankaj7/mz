import 'dart:async';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

void main() {
  group('collection pagination application boundary', () {
    late PaginationState state;
    late List<Object> applied;

    setUp(() {
      state = PaginationState()..registerAll(['group-a', 'group-b']);
      applied = [];
      addTearDown(state.close);
    });

    CollectionPaginationAdapter<Object> adapter(
      DataLoader<Object> loader, {
      void Function()? onApply,
    }) {
      final value = CollectionPaginationAdapter<Object>(
        id: 'group-a',
        state: state,
        pageSize: 20,
        loader: loader,
        requestBuilder: (token) => PageRequest(
          token: token,
          groups: const [GroupCriteria(id: 'department')],
          extra: const {'parentId': 'department-1'},
        ),
        apply: (response, mode, {required initial}) {
          applied.addAll(response.items);
          onApply?.call();
        },
      );
      addTearDown(value.dispose);
      return value;
    }

    test('coalesces requests and keeps exact objects/context', () async {
      final pending = Completer<PageResponse<Object>>();
      var calls = 0;
      final value = adapter((request) {
        calls++;
        expect(request.extra, {'parentId': 'department-1'});
        expect(request.groups, const [GroupCriteria(id: 'department')]);
        return pending.future;
      });
      final first = value.load();
      final second = value.load();
      final item = Object();
      pending.complete(PageResponse(items: [item]));
      await Future.wait([first, second]);
      expect(calls, 1);
      expect(identical(applied.single, item), isTrue);
    });

    test('records loader error and supports an explicit retry', () async {
      var attempts = 0;
      final value = adapter((request) async {
        if (attempts++ == 0) throw StateError('failed');
        return const PageResponse(items: [Object()]);
      });
      await expectLater(value.load(), throwsStateError);
      expect(state.hasError('group-a'), isTrue);
      await value.load();
      expect(applied, hasLength(1));
      expect(state.hasError('group-a'), isFalse);
    });

    test(
      'reset fences the old result while permitting a new request',
      () async {
        final pending = <Completer<PageResponse<Object>>>[];
        final value = adapter((request) {
          final response = Completer<PageResponse<Object>>();
          pending.add(response);
          return response.future;
        });
        final old = value.load();
        value.reset();
        state.reset('group-a');
        final fresh = value.load();
        final item = Object();
        pending[1].complete(PageResponse(items: [item]));
        await fresh;
        pending[0].complete(const PageResponse(items: [Object()]));
        await old;
        expect(applied, [item]);
      },
    );

    test(
      'disposal consumes a late failure and preserves shared state',
      () async {
        final pending = Completer<PageResponse<Object>>();
        final value = adapter((request) => pending.future);
        final loading = value.load();
        value.dispose();
        pending.completeError(StateError('late'));
        await loading;
        state.startLoading('group-b');
        expect(state.isLoading('group-b'), isTrue);
        expect(applied, isEmpty);
      },
    );

    test('reset during application cannot overwrite the newer state', () async {
      late CollectionPaginationAdapter<Object> value;
      value = adapter(
        (request) async => const PageResponse(
          items: [Object()],
          nextToken: OffsetToken(20),
        ),
        onApply: () {
          value.reset();
          state.reset('group-a');
        },
      );
      await value.load();
      expect(state.getToken('group-a'), PageToken.empty);
    });

    test('reset and disposal leave unrelated groups untouched', () async {
      state.complete('group-b', nextToken: const OffsetToken(80));
      final value = adapter((request) async => const PageResponse.empty());
      value.reset();
      value.dispose();
      expect(state.getToken('group-b'), const OffsetToken(80));
    });

    test(
      'synchronous throw from startLoad fails cleanly and allows retry',
      () async {
        var shouldThrow = true;
        var loaderCalls = 0;
        final value = CollectionPaginationAdapter<Object>(
          id: 'group-a',
          state: state,
          pageSize: 20,
          startLoad: () {
            if (shouldThrow) throw StateError('startLoad failed');
            return (store) => store();
          },
          loader: (request) async {
            loaderCalls++;
            return const PageResponse(items: [Object()]);
          },
          requestBuilder: (token) => PageRequest(token: token),
          apply: (response, mode, {required initial}) {
            applied.addAll(response.items);
          },
        );
        addTearDown(value.dispose);

        final first = value.load();
        expect(state.isLoading('group-a'), isFalse);
        expect(state.hasError('group-a'), isTrue);
        await expectLater(first, throwsStateError);
        expect(loaderCalls, 0);

        shouldThrow = false;
        await value.load();
        expect(loaderCalls, 1);
        expect(applied, hasLength(1));
        expect(state.hasError('group-a'), isFalse);
      },
    );

    test('synchronous PageLoadCancelled from startLoad or loader clears '
        'isLoading synchronously and restores prior state', () async {
      state.complete('group-a', nextToken: const OffsetToken(20));
      var cancelStart = true;
      var cancelLoader = false;
      var ended = 0;
      final value = CollectionPaginationAdapter<Object>(
        id: 'group-a',
        state: state,
        pageSize: 20,
        startLoad: () {
          if (cancelStart) throw const PageLoadCancelled('start');
          return (store) {
            store();
            ended++;
          };
        },
        loader: (request) {
          if (cancelLoader) throw const PageLoadCancelled('loader');
          return Future.value(const PageResponse(items: [Object()]));
        },
        requestBuilder: (token) => PageRequest(token: token),
        apply: (response, mode, {required initial}) {
          applied.addAll(response.items);
        },
      );
      addTearDown(value.dispose);

      final f1 = value.load();
      expect(state.isLoading('group-a'), isFalse);
      expect(state.getToken('group-a'), const OffsetToken(20));
      await expectLater(f1, throwsA(isA<PageLoadCancelled>()));

      cancelStart = false;
      cancelLoader = true;
      final f2 = value.load();
      expect(state.isLoading('group-a'), isFalse);
      expect(state.getToken('group-a'), const OffsetToken(20));
      expect(ended, 1);
      await expectLater(f2, throwsA(isA<PageLoadCancelled>()));

      cancelLoader = false;
      await value.load();
      expect(applied, hasLength(1));
      expect(ended, 2);
    });
  });
}
