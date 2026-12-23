// The rule for diagnostics, as Flutter's widgets keep it:
// every exported widget reports each value it holds besides its child in
// debugFillProperties (a settings object as a DiagnosticsProperty with
// defaultValue null, a callback as there or not), so the inspector and a
// widget tree dump show how a table is set up. Fails for a new widget or
// a new field that is not reported. lib_diagnostics_test.dart checks the
// settings objects.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

const _baseline = 'test/support/public_api_baseline.txt';

/// Values a widget reports another way, and how.
const _reportedOtherwise = {
  // Its data's own properties, flattened, as `ThemeData` themes do.
  'MzTableTheme': {'data'},
};

/// The table widgets, checked by what they report (MzTable reports its
/// sliver's settings through the sliver it builds), with every field.
final _reportedLive = <String, Diagnosticable Function()>{
  'MzTable': () => MzTable.builder(
    rowCount: 1,
    columns: const [MzColumn(id: 'a', title: 'A')],
  ),
  'MzTableSlots': () => const MzTableSlots(child: SizedBox.shrink()),
  'MzSliverTable': () => MzSliverTable.builder(
    rowCount: 1,
    columns: const [MzColumn(id: 'a', title: 'A')],
  ),
};

/// The sources of lib/src, by path, in path order, so a class is found
/// the same way on every platform.
final _sources = {
  for (final f
      in Directory('lib/src')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path)))
    f.path: f.readAsStringSync(),
};

/// The body of class [name] in lib/src, or null.
String? _bodyOf(String name) {
  final declaration = RegExp(
    r'^(?:@\w+\s*)*(?:(?:final|base|sealed|abstract|interface)\s+)*class\s+' +
        name +
        r'\b[^{]*\{',
    multiLine: true,
  );
  for (final text in _sources.values) {
    final m = declaration.firstMatch(text);
    if (m == null) continue;
    var depth = 0;
    for (var i = m.end - 1; i < text.length; i++) {
      if (text[i] == '{') depth++;
      if (text[i] == '}' && --depth == 0) return text.substring(m.end, i);
    }
  }
  return null;
}

/// The public fields of [body].
Iterable<String> _fields(String body) => RegExp(
  r'^  final [\w<>?,. ()\[\]{}]+? ([a-z]\w*);',
  multiLine: true,
).allMatches(body).map((m) => m[1]!);

/// The text of [body]'s debugFillProperties, or null.
String? _report(String body) => RegExp(
  r'void debugFillProperties\(.*?\n  \}',
  dotAll: true,
).firstMatch(body)?[0];

void main() {
  final widgets = {
    for (final m in RegExp(
      r'^(\w+): class \w+(?:<[^>]*>)? extends (?:\w*Widget|InheritedNotifier|'
      r'InheritedTheme|InheritedModel)\b',
      multiLine: true,
    ).allMatches(File(_baseline).readAsStringSync()))
      if (_bodyOf(m[1]!) case final body?) m[1]!: body,
  };

  test('the library has its widgets', () {
    expect(widgets.keys, containsAll(['MzTable', 'MzSliverTable']));
  });

  test('every exported widget reports every value it holds', () {
    final missing = <String>[];
    for (final MapEntry(key: name, value: body) in widgets.entries) {
      if (_reportedLive.containsKey(name)) continue;
      final report = _report(body) ?? '';
      for (final field in _fields(body)) {
        if (field == 'child' ||
            (_reportedOtherwise[name]?.contains(field) ?? false)) {
          continue;
        }
        if (!report.contains("'$field'")) missing.add('$name.$field');
      }
    }
    expect(missing, isEmpty, reason: 'report them in debugFillProperties');
  });

  test('the tables report every field they hold, read from what they '
      'report', () {
    final missing = <String>[];
    for (final MapEntry(key: name, value: make) in _reportedLive.entries) {
      final names = {
        for (final p in make().toDiagnosticsNode().getProperties()) p.name,
      };
      final fields = _fields(widgets[name]!).toList();
      expect(fields, isNotEmpty, reason: name);
      for (final field in fields) {
        if (!names.contains(field)) missing.add('$name.$field');
      }
    }
    expect(missing, isEmpty, reason: 'report them in debugFillProperties');
  });
}
