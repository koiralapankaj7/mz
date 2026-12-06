import 'package:test/test.dart';

import 'fixtures/barrels_together.dart';

void main() {
  test('mz_collection.dart and pagination.dart export together', () {
    // Resolves only when both libraries name the same declarations.
    const response = PageResponse<String>(items: ['a']);
    final store = PageStore<String>();
    addTearDown(store.dispose);
    store.addResponse(response);
    expect(store.items, ['a']);
    expect(
      const PageRequest().token,
      PageToken.empty,
    );
  });
}
