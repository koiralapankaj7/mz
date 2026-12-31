// MzRowCell and MzRowCellText: what a row keeps of each cell of its window
// between its layout and its paint.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/extension.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/mz_row_cell.dart';

const _column = MzColumn(id: 'a', width: MzColumnWidth.fixed(80));

MzCachedParagraph _line(MzTextCache cache, String text) => cache.paragraph(
  text,
  const TextStyle(fontSize: 14),
  TextDirection.ltr,
  TextScaler.noScaling,
)..retain();

void main() {
  test('a text sits in its cell by its padding and vertical alignment', () {
    final cache = MzTextCache();
    addTearDown(cache.dispose);
    final paragraph = _line(cache, 'x');
    addTearDown(paragraph.release);
    const padding = EdgeInsets.fromLTRB(8, 4, 8, 6);
    MzRowCellText at(double alignY) =>
        MzRowCellText(paragraph, 8, padding, alignY, cut: false);
    final (top, middle, bottom) = (at(-1), at(0), at(1));
    const height = 40.0;
    final room = height - padding.vertical - paragraph.height;
    expect(top.at(height), const Offset(8, 4));
    expect(middle.at(height), Offset(8, 4 + room / 2));
    expect(bottom.at(height), Offset(8, 4 + room));
    expect(top.height, paragraph.height + 10);
  });

  test('a band cell ends at its last leaf; other cells end nowhere', () {
    const group = MzColumnGroup(id: 'g', children: [_column]);
    expect(MzRowCell(_column, MzColumnPin.none, 80, null).end, isNull);
    expect(
      MzRowCell(_column, MzColumnPin.none, 80, null, group: group).end,
      'a',
    );
    expect(
      MzRowCell(
        _column,
        MzColumnPin.none,
        160,
        null,
        ids: const ['a', 'b'],
        group: group,
      ).end,
      'b',
    );
  });

  test('clear lets go of what the last layout read and laid out', () {
    final cache = MzTextCache(capacity: 0);
    addTearDown(cache.dispose);
    final text = _line(cache, 'value');
    final cell = MzRowCell(_column, MzColumnPin.none, 80, null)
      ..content = 'value'
      ..shown = 'value'
      ..laidOut = MzRowCellText(text, 8, EdgeInsets.zero, 0, cut: true)
      ..read = 'value'
      ..note = 'note';
    expect(identical(cell.read, MzRowCell.unread), isFalse);
    cell.clear();
    expect(cell.content, isNull);
    expect(cell.shown, isNull);
    expect(cell.laidOut, isNull);
    expect(cell.note, isNull);
    expect(identical(cell.read, MzRowCell.unread), isTrue);
    // Its one hold went with it: one more release is one too many.
    expect(text.release, throwsAssertionError);
  });
}
