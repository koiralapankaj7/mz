// The rule for diagnostics (the README's "Diagnostics"): every exported
// widget that holds a value besides its child reports it in
// debugFillProperties, and every settings object (what a table takes for
// a feature: a field of MzTable / MzSliverTable, or of such an object,
// declared @immutable in lib/src) is Diagnosticable and reports its
// fields, a callback as there or not; MzTable and MzSliverTable report
// each settings object they hold (table/mz_table_diagnostics_test reads
// what they report). Fails for a new widget or settings object that does
// not.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _baseline = 'test/support/public_api_baseline.txt';

/// Widgets with nothing to report but their child.
const _childOnly = {'MzMaterialTableTheme', 'MzMaterialTimelineTheme'};

/// The sources (lib/src), by path, in path order: the order a directory
/// lists in differs between platforms.
final Map<String, String> _sources = {
  for (final f
      in Directory('lib/src')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path)))
    f.path: f.readAsStringSync(),
};

/// The body of class [name] in lib/src, after its declaration, and the
/// declaration's text before its body.
({String head, String body})? _classOf(String name) {
  final declaration = RegExp(
    r'^((?:@\w+\s*)*(?:(?:final|base|sealed|abstract|interface)\s+)*class\s+' +
        name +
        r'\b[^{]*)\{',
    multiLine: true,
  );
  for (final text in _sources.values) {
    final m = declaration.firstMatch(text);
    if (m == null) continue;
    var depth = 0;
    for (var i = m.end - 1; i < text.length; i++) {
      if (text[i] == '{') depth++;
      if (text[i] == '}' && --depth == 0) {
        final before = text.substring(0, m.start);
        final annotations = before.substring(
          before.lastIndexOf(RegExp(r'\n\n|;\n|}\n')) + 1,
        );
        return (head: annotations + m[1]!, body: text.substring(m.end, i));
      }
    }
  }
  return null;
}

/// The public fields of [body], by name, with their types.
Map<String, String> _fields(String body) => {
  for (final m in RegExp(
    r'^  final ([\w<>?,. ()\[\]{}]+?) ([a-z]\w*);',
    multiLine: true,
  ).allMatches(body))
    m[2]!: m[1]!,
};

void main() {
  test('every exported widget with a value reports it', () {
    final widgets = {
      for (final m in RegExp(
        r'^(?:[\w.]+\s+)?(\w+): class \w+(?:<[^>]*>)? extends (?:\w*Widget|'
        r'InheritedNotifier|InheritedTheme|InheritedModel)\b',
        multiLine: true,
      ).allMatches(File(_baseline).readAsStringSync()))
        m[1]!,
    };
    expect(widgets, isNotEmpty);
    final missing = [
      for (final name in widgets)
        if (_classOf(name) case final c?
            when !_childOnly.contains(name) &&
                _fields(c.body).keys.any((f) => f != 'child') &&
                !c.body.contains('void debugFillProperties('))
          name,
    ];
    expect(missing, isEmpty, reason: 'add debugFillProperties');
  });

  test('every settings object is Diagnosticable and reports its fields', () {
    Set<String> settingsIn(String owner) => {
      for (final type in _fields(_classOf(owner)!.body).values)
        if (RegExp(r'^(Mz\w+)').firstMatch(type)?[1] case final name?
            when _classOf(name)?.head.contains('@immutable') ?? false)
          name,
    };
    final settings = <String>{};
    for (final table in ['MzTable', 'MzSliverTable']) {
      final own = settingsIn(table);
      final report = _classOf(table)!.body;
      final fields = _fields(report);
      // MzTable reports its sliver's settings through the sliver it builds
      // (table/mz_table_diagnostics_test reads what it reports).
      if (table == 'MzSliverTable') {
        for (final MapEntry(key: field, value: type) in fields.entries) {
          if (own.any(type.startsWith)) {
            expect(
              RegExp("'$field',\\s*$field\\b").hasMatch(report),
              isTrue,
              reason: '$table reports $field',
            );
          }
        }
      }
      settings.addAll(own);
    }
    // Feature columns that take their own settings object.
    settings
      ..add('MzCheckboxColumn')
      ..add('MzTimelineEditing');
    final missing = [
      for (final name in settings)
        if (_classOf(name)! case final c
            when !c.head.contains('Diagnosticable') ||
                (_fields(c.body).isNotEmpty &&
                    !c.body.contains('void debugFillProperties(')))
          name,
    ];
    expect(missing, isEmpty, reason: 'mix in Diagnosticable and report');

    // The values they hold (the state a feature shows, such as the
    // selected rows, and smaller parts) describe themselves too: as
    // Diagnosticable, or with a toString (a sealed value: its subtypes).
    final values = {for (final name in settings) ...settingsIn(name)}
      ..removeAll(settings);
    expect(values, contains('MzSelectedRows'));
    bool describes(String name) {
      final c = _classOf(name)!;
      if (c.head.contains('Diagnosticable') ||
          c.body.contains('String toString(')) {
        return true;
      }
      final subtypes = RegExp(
        r'class (\w+)(?:<[^>]*>)? extends ' + name + r'\b',
      ).allMatches(_sources.values.join('\n')).map((m) => m[1]!).toList();
      return c.head.contains('sealed') &&
          subtypes.isNotEmpty &&
          subtypes.every((s) => _classOf(s)!.body.contains('String toString('));
    }

    expect([
      for (final v in values)
        if (!describes(v)) v,
    ], isEmpty);
  });
}
