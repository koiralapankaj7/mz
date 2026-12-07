// Fails when a lib/ comment names a table type, function or member that
// does not exist (a 1.x name such as `MzTable.validateRow`, `MzTableData`
// or `mzCountFilterValues`): `[MzX]` / `MzX`, `[mzX]` / `mzX` and
// `[MzX.member]` / `MzX.member` references (lowercase `mzX` ones in
// brackets or backticks), in `///` docs, `//` comments, doc samples and
// string literals such as assert messages, must name a type or function
// declared in lib/ (or a type of mz_slivers) and, for a
// member, one its declaring file has. The stale
// references still in internals of other areas are listed below, per
// file; the list may only shrink. A second test does the same for every
// other `[Name]` / `Name` and `[_name]` / `_name` reference: a type must
// be declared in lib/, the workspace packages it depends on, Flutter or
// the Dart SDK (`SliverPinnedHeader`, `CellContainer` are not), a private
// name must be in lib/'s code (`_RenderMzCellRow` is not). A third test
// checks that the doc samples pass a constructor only named parameters it
// has.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Stale references lib/ still has, per file and name, with the reason.
/// Empty: keep it so.
const _allowed = <String, Map<String, int>>{};

/// Types lib/ docs name from packages the table does not depend on.
const _otherPackages = {
  'CVTable', // collection_view
  'SelectionManager', // mz_collection
  'TableView', // two_dimensional_scrollables
  'TableVicinity', // two_dimensional_scrollables
};

final _declaration = RegExp(
  '^(?:abstract |sealed |final |base |interface |mixin )*'
  r'(?:class|enum|typedef|extension type|extension|mixin)\s+(\w+)',
  multiLine: true,
);
final _function = RegExp(
  // A record return type, `(int, int)?`, too.
  r'^(?:(?:\([\w<>?,\s]*\)\??|[\w<>?,\s])+\s)?(\w+)\s*(?:<[^>]*>)?\(',
  multiLine: true,
);
final _variable = RegExp(
  r'^(?:const|final|var)\s+(?:\w+\s+)?(\w+)\s*=',
  multiLine: true,
);
final _reference = RegExp(
  r'(?:[\[`]([Mm]z\w+)|(?<![\w/:])(Mz[A-Z]\w*))(?:\.(\w+))?',
);

/// A line start that opens a string literal.
final _inString = RegExp('[\'"]');

/// Members every enum has.
const _enumMembers = {'index', 'name', 'values'};
final _external = RegExp(
  r'(?:class|enum|typedef|extension type|extension|mixin)\s+(?:class\s+)?'
  r'(\w+)',
);

/// A `[Name]` / `Name` or `[_name]` / `_name` reference.
final _anyReference = RegExp(r'[\[`](_?[A-Z]\w*|_\w+)');

/// The lib/ folders of [names] from `.dart_tool/package_config.json`.
List<String> _packageRoots(Set<String> names) {
  final config = jsonDecode(
    File('.dart_tool/package_config.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final base = Directory('.dart_tool').absolute.uri;
  return [
    for (final package
        in (config['packages']! as List).cast<Map<String, Object?>>())
      if (names.contains(package['name']))
        base
            .resolve('${package['rootUri']}/')
            .resolve('${package['packageUri']}')
            .toFilePath(),
  ];
}

Iterable<File> _dartFiles(String root) =>
    Directory(root)
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));

void main() {
  test('lib/ docs name only types and members that exist', () {
    final sources = {
      for (final file in _dartFiles('lib'))
        file.path.replaceAll(r'\', '/'): file.readAsStringSync(),
    };
    final declared = <String>{};
    final filesOf = <String, List<String>>{};
    for (final MapEntry(key: path, value: source) in sources.entries) {
      for (final m in _declaration.allMatches(source)) {
        declared.add(m[1]!);
        (filesOf[m[1]!] ??= []).add(path);
      }
      for (final m in _function.allMatches(source)) {
        declared.add(m[1]!);
      }
      for (final m in _variable.allMatches(source)) {
        declared.add(m[1]!);
      }
    }
    for (final package in _packageRoots(const {'mz_slivers'})) {
      for (final file in _dartFiles(package)) {
        for (final m in _external.allMatches(file.readAsStringSync())) {
          declared.add(m[1]!);
        }
      }
    }
    final code = {
      for (final MapEntry(key: path, value: source) in sources.entries)
        path: source.replaceAll(RegExp('///.*'), ''),
    };
    final found = <String, Map<String, int>>{};
    for (final MapEntry(key: path, value: source) in sources.entries) {
      for (final line in source.split('\n')) {
        final comment = line.trimLeft().startsWith('//');
        for (final m in _reference.allMatches(line)) {
          // Outside comments, only names inside a string (assert messages).
          if (!comment && !_inString.hasMatch(line.substring(0, m.start))) {
            continue;
          }
          final name = (m[1] ?? m[2])!;
          final member = m[3];
          String? stale;
          if (!declared.contains(name)) {
            stale = name;
          } else if (member != null &&
              !_enumMembers.contains(member) &&
              filesOf.containsKey(name) &&
              member[0] != member[0].toUpperCase()) {
            // `[Name.new]` is the unnamed constructor: it exists where the
            // code declares `Name(`.
            final word = member == 'new'
                ? RegExp('\\b$name\\s*\\(')
                : RegExp('\\b$member\\b');
            if (!filesOf[name]!.any((f) => word.hasMatch(code[f]!))) {
              stale = '$name.$member';
            }
          }
          if (stale == null) continue;
          final counts = found[path] ??= {};
          counts[stale] = (counts[stale] ?? 0) + 1;
        }
      }
    }
    expect(found, _allowed);
  });
  test('lib/ docs name only Flutter, Dart and workspace types and private '
      'names that exist', () {
    final sources = {
      for (final file in _dartFiles('lib'))
        file.path.replaceAll(r'\', '/'): file.readAsStringSync(),
    };
    final declared = {..._otherPackages};
    for (final root in [
      'lib',
      ..._packageRoots(const {
        'cupertino_ui',
        'flutter',
        'flutter_test',
        'listen',
        'material_ui',
        'mz_slivers',
        'sky_engine',
      }),
    ]) {
      for (final file in _dartFiles(root)) {
        for (final m in _external.allMatches(file.readAsStringSync())) {
          declared.add(m[1]!);
        }
      }
    }
    final code = sources.values
        .map((source) => source.replaceAll(RegExp('//.*'), ''))
        .join('\n');
    final found = <String, Set<String>>{};
    for (final MapEntry(key: path, value: source) in sources.entries) {
      for (final line in source.split('\n')) {
        if (!line.trimLeft().startsWith('//')) continue;
        for (final m in _anyReference.allMatches(line)) {
          final name = m[1]!;
          // Type parameters (`T`, `K`).
          if (name.length <= 2 && name.toUpperCase() == name) continue;
          final known = name.startsWith('_')
              ? RegExp('\\b${RegExp.escape(name)}\\b').hasMatch(code)
              : declared.contains(name);
          if (!known) (found[path] ??= {}).add(name);
        }
      }
    }
    expect(found, isEmpty);
  });
  test("lib/ doc samples pass only parameters the table's constructors "
      'take', () {
    final sources = {
      for (final file in _dartFiles('lib'))
        file.path.replaceAll(r'\', '/'): file.readAsStringSync(),
    };
    final all = sources.values.join('\n');
    final found = <String, List<String>>{};
    for (final MapEntry(key: path, value: source) in sources.entries) {
      for (final sample in _samples(source)) {
        for (final call in _call.allMatches(sample)) {
          final name = call[1]! + (call[2] ?? '');
          final params = _parameters(all, name);
          if (params == null) continue;
          for (final arg in _namedArguments(sample, call.end)) {
            if (!params.contains(arg)) {
              (found[path] ??= []).add('$name($arg:)');
            }
          }
        }
      }
    }
    expect(found, isEmpty);
  });
}

/// The ```dart blocks of the `///` docs in [source], without the slashes.
Iterable<String> _samples(String source) sync* {
  final lines = [
    for (final line in source.split('\n'))
      if (line.trimLeft().startsWith('///'))
        line.trimLeft().substring(3)
      else
        '',
  ];
  StringBuffer? sample;
  for (final line in lines) {
    if (line.trim() == '```dart') {
      sample = StringBuffer();
    } else if (sample != null && line.trim() == '```') {
      yield sample.toString();
      sample = null;
    } else {
      sample?.writeln(line);
    }
  }
}

/// A call of a table constructor: `MzX(`, `MzX<T>(` or `MzX<T>.named(`.
final _call = RegExp(r'\b(Mz[A-Z]\w*)(?:<[\w<>?, ]*>)?(\.\w+)?\(');

/// The names of the named parameters of constructor [name] (`MzX` or
/// `MzX.named`), or null when lib/ declares none of that name with named
/// parameters.
Set<String>? _parameters(String all, String name) {
  final start = RegExp(
    '^\\s*(?:const |factory )?${RegExp.escape(name)}\\(\\{',
    multiLine: true,
  ).firstMatch(all);
  if (start == null) return null;
  final names = <String>{};
  var depth = 0;
  final part = StringBuffer();
  for (var i = start.end; i < all.length; i++) {
    final c = all[i];
    if ('([{<'.contains(c)) depth++;
    if (')]}>'.contains(c)) {
      if (depth == 0) break;
      depth--;
    }
    if (depth == 0 && c == ',') {
      names.add(_parameterName(part.toString()));
      part.clear();
    } else {
      part.write(c);
    }
  }
  names.add(_parameterName(part.toString()));
  return names;
}

String _parameterName(String part) {
  final declaration = part.split('=').first;
  final words = RegExp(r'\w+').allMatches(declaration).toList();
  if (words.isEmpty) return '';
  final name = words.last[0]!;
  return declaration.contains('this._') && name.startsWith('_')
      ? name.substring(1)
      : name;
}

/// The named arguments of the call whose `(` ends at [open] in [sample].
List<String> _namedArguments(String sample, int open) {
  final names = <String>[];
  var depth = 0;
  var start = true;
  for (var i = open; i < sample.length; i++) {
    final c = sample[i];
    if ('([{'.contains(c)) {
      depth++;
    } else if (')]}'.contains(c)) {
      if (depth == 0) break;
      depth--;
    } else if (depth == 0 && c == ',') {
      start = true;
      continue;
    }
    if (depth == 0 && start && c.trim().isNotEmpty) {
      start = false;
      final m = RegExp(r'(\w+)\s*:(?!:)').matchAsPrefix(sample, i);
      if (m != null) names.add(m[1]!);
    }
  }
  return names;
}
