// The navigation search finds every API name FEATURES.md maps to a page.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mz_collection_example/shell/feature_api_names.dart';
import 'package:mz_collection_example/shell/feature_catalog.dart';

/// Cells of a Markdown table row; a `|` inside backticks is not a separator.
List<String> _cells(String row) {
  final cells = <String>[];
  final cell = StringBuffer();
  var code = false;
  for (final char in row.trim().split('')) {
    if (char == '`') code = !code;
    if (char == '|' && !code) {
      cells.add(cell.toString().trim());
      cell.clear();
    } else {
      cell.write(char);
    }
  }
  return cells.skip(1).toList();
}

/// API names of each page id, from the FEATURES.md tables: every
/// identifier in a code span, and the span itself when it is a dotted name.
Map<String, Set<String>> _namesByPage() {
  final ids = {for (final entry in featureCatalog) entry.id};
  final names = <String, Set<String>>{};
  final identifier = RegExp('[A-Za-z_][A-Za-z0-9_]*');
  final dotted = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)+$');
  for (final line in File('FEATURES.md').readAsLinesSync()) {
    if (!line.startsWith('|') || line.startsWith('| ---')) continue;
    final cells = _cells(line);
    if (cells.length < 2 || cells.first == 'Feature') continue;
    final pages = RegExp(
      '[a-z][a-z-]*',
    ).allMatches(cells[1]).map((m) => m[0]!).where(ids.contains);
    for (final span in RegExp('`([^`]+)`').allMatches(cells[0])) {
      final code = span[1]!;
      final found = {
        for (final m in identifier.allMatches(code)) m[0]!,
        if (dotted.hasMatch(code)) code,
      };
      for (final page in pages) {
        (names[page] ??= <String>{}).addAll(found);
      }
    }
  }
  return names;
}

void main() {
  test('every FEATURES.md API name finds its page in the navigation', () {
    final expected = _namesByPage();
    expect(expected, isNotEmpty);
    final missing = <String>[];
    for (final MapEntry(key: id, value: names) in expected.entries) {
      final entry = featureCatalog.firstWhere((e) => e.id == id);
      for (final name in names) {
        if (!entry.matches(name)) missing.add('$id: $name');
      }
    }
    final source = StringBuffer()
      ..writeln('// API names from FEATURES.md, by page id; the navigation')
      ..writeln('// search matches them. test/feature_index_test.dart keeps')
      ..writeln('// this list in step with FEATURES.md.')
      ..writeln('const Map<String, List<String>> featureApiNames = {');
    for (final entry in featureCatalog) {
      final names = (expected[entry.id]?.toList() ?? [])..sort();
      if (names.isEmpty) continue;
      source.writeln("  '${entry.id}': [");
      for (final name in names) {
        source.writeln("    '$name',");
      }
      source.writeln('  ],');
    }
    source.writeln('};');
    expect(
      missing,
      isEmpty,
      reason: 'Replace lib/shell/feature_api_names.dart with:\n\n$source',
    );
  });

  test('navigation search finds setExpanded on the grouping page', () {
    final hits = featureCatalog.where((e) => e.matches('setexpanded'));
    expect(hits.map((e) => e.id), contains('grouping'));
  });

  test('every indexed page id exists', () {
    final ids = {for (final entry in featureCatalog) entry.id};
    expect(ids, containsAll(featureApiNames.keys));
  });
}
