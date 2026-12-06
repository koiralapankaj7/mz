import 'dart:typed_data';

import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

void main() {
  test('held closed state releases payload, tokens and hints silently', () {
    final payload = Uint8List(65536);
    final state = PaginationState()
      ..register('group/a', initialToken: _PayloadToken(payload))
      ..fail('group/a', payload)
      ..setHint('group/a', hasMore: true);
    final ids = state.ids;
    final hints = state.hintedIds;
    var notifications = 0;
    state
      ..addChangeListener(() => notifications++)
      ..close();
    expect(state.count, 0);
    expect(state.getError('group/a'), isNull);
    expect(state.getHint('group/a'), isNull);
    expect(ids, isEmpty);
    expect(hints, isEmpty);
    expect(notifications, 0);
    expect(state.hasListeners, isFalse);
    state.dispose();
    expect(state.count, 0);
  });
  test(
    'retired registration, start, token, error and hints cannot refill maps',
    () {
      final state = PaginationState()
        ..dispose()
        ..register('a')
        ..registerAll(['b'])
        ..addEdge(PaginationEdge.leading)
        ..addEdges([PaginationEdge.trailing]);
      expect(state.startLoading('a'), isFalse);
      state
        ..complete('a', nextToken: const CursorToken('late'))
        ..fail('a', Uint8List(65536))
        ..reset('a')
        ..resetAll()
        ..setHint('a', hasMore: true)
        ..setHints({'b': true});
      expect(state.count, 0);
      expect(state.hintedIds, isEmpty);
      expect(state.isAnyLoading, isFalse);
      expect(state.loadableIds, isEmpty);
    },
  );
  test('held default owner retires its state error payload', () {
    final owner = Paginator<int>.manual();
    final state = owner.triggers
      ..register('group/a')
      ..fail('group/a', Uint8List(65536));
    owner.dispose();
    expect(state.isDisposed, isTrue);
    expect(state.count, 0);
    expect(state.getError('group/a'), isNull);
  });
  test('borrowed state survives paginator close until caller close', () {
    final state = PaginationState(ids: ['group/a']);
    final owner = Paginator<int>.manual(triggers: state);
    state.fail('group/a', Uint8List(65536));
    owner.dispose();
    expect(state.isDisposed, isFalse);
    expect(state.hasError('group/a'), isTrue);
    state.reset('group/a');
    expect(state.startLoading('group/a'), isTrue);
    state.complete('group/a', nextToken: const CursorToken('next'));
    expect(state.getToken('group/a'), const CursorToken('next'));
    state.dispose();
    expect(state.count, 0);
  });
}

class _PayloadToken extends PageToken {
  const _PayloadToken(this.payload);
  final Uint8List payload;
}
