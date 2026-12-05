// The test-port ledger (test/legacy_ledger.md): one row per legacy test
// file, each with a valid status and its note, a ported row's file in the
// new tree, and none pending, since stage 9 deleted test/legacy/ (the
// files are in git history).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A row of the ledger: the legacy test file (relative to test/legacy),
/// its status and the note in the last column.
typedef _Row = ({String file, String status, String note});

final _row = RegExp(r'^\| `([^`]+)` \| (\w+) \|(.*)\|$');

List<_Row> _rows() => [
  for (final line in File('test/legacy_ledger.md').readAsLinesSync())
    if (_row.firstMatch(line) case final m?)
      (file: m[1]!, status: m[2]!, note: m[3]!.trim()),
];

/// The new-tree test file a ported row names: the note, or its first
/// backticked path when a remark follows it (what of the file waits for a
/// later stage, as `` `columns/x_test.dart`; `write:` is stage 4 ``).
String _portedPath(String note) {
  final first = RegExp('^`([^`]+)`').firstMatch(note);
  return first != null ? first[1]! : note.replaceAll('`', '');
}

void main() {
  final rows = _rows();

  test('the ledger has one row per legacy test file', () {
    final files = rows.map((r) => r.file).toList();
    expect(files.toSet(), hasLength(files.length), reason: 'duplicate rows');
    // Stage 9 deleted the legacy tests; their 525 files keep a row each.
    expect(files, hasLength(525));
    expect(Directory('test/legacy').existsSync(), isFalse);
  });

  test('every row has a status and its note', () {
    const statuses = {'pending', 'ported', 'moved', 'replaced', 'dropped'};
    expect([
      for (final r in rows)
        if (!statuses.contains(r.status)) '${r.file}: ${r.status}',
    ], isEmpty);
    expect(
      [
        for (final r in rows)
          if (r.status != 'pending' && r.note.isEmpty) r.file,
      ],
      isEmpty,
      reason: 'a ported, replaced or dropped row says where or why',
    );
    expect(
      [
        for (final r in rows)
          if (r.status == 'ported' &&
              !File('test/${_portedPath(r.note)}').existsSync())
            '${r.file}: ${r.note}',
      ],
      isEmpty,
      reason:
          'a ported row names a test file of the new tree (under test/) '
          'first',
    );
    if (Directory('../mz_timeline').existsSync()) {
      expect(
        [
          for (final r in rows)
            if (r.status == 'moved' &&
                !File('../mz_timeline/test/${_portedPath(r.note)}')
                    .existsSync())
              '${r.file}: ${r.note}',
        ],
        isEmpty,
        reason: "a moved row names a test file of mz_timeline's tree first",
      );
    }
  });

  test('no row is pending: stage 9 deleted the legacy tests', () {
    expect(rows.where((r) => r.status == 'pending'), isEmpty);
  });

  test('the ledger lists rows', () => expect(rows, isNotEmpty));
}
