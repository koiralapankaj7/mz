import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/src/rendering/mz_cell_parent_data.dart';

void main() {
  test('names its column', () {
    final data = MzCellParentData()..columnId = 'price';
    expect(data.columnId, 'price');
    expect(data.toString(), contains('column=price'));
  });
}
