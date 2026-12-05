// The feature inventory of an example's FEATURES.md: every public name of
// a package's barrels, with the gallery pages that use it. Generated from
// the barrels' export directives and the pages' code; each example's
// features_inventory_test compares its FEATURES.md with it (dart:io: tests
// and tools only, never imported by the app).

import 'dart:io';

/// Where the generated part of a FEATURES.md starts.
const featuresBegin = '<!-- generated inventory: do not edit below -->';

/// The generated part of a FEATURES.md, after [featuresBegin]: per
/// library and source folder, each name the [barrels] export with the
/// gallery pages whose code names it.
///
/// [barrels] are (package, its lib folder from the example, barrel file).
/// [pages] are the example's source folders, with the prefix their files
/// are listed under: (`lib/pages/`, '') lists `<folder>/<file>`.
String featuresInventory({
  required List<(String, String, String)> barrels,
  required List<(String, String)> pages,
}) {
  final code = <String, String>{
    for (final (dir, prefix) in pages)
      for (final file in Directory(
        dir,
      ).listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart'))
          prefix +
              file.path
                  .replaceAll(r'\', '/')
                  .substring(dir.length)
                  .replaceFirst(RegExp(r'\.dart$'), ''): _code(
            file.readAsStringSync(),
          ),
  };
  final out = StringBuffer();
  for (final (package, lib, barrel) in barrels) {
    final names = <String, String>{};
    _exports(File('$lib/$barrel'), names, from: null);
    out.writeln('${out.isEmpty ? '\n' : ''}## package:$package/$barrel\n');
    final byFolder = <String, List<String>>{};
    for (final MapEntry(key: name, value: folder) in names.entries) {
      (byFolder[folder] ??= []).add(name);
    }
    for (final folder in byFolder.keys.toList()..sort()) {
      out.writeln('### $folder\n');
      for (final name in byFolder[folder]!..sort()) {
        final word = RegExp('\\b${RegExp.escape(name)}\\b');
        final shown = [
          for (final MapEntry(key: page, value: source) in code.entries)
            if (word.hasMatch(source)) page,
        ]..sort();
        final where = shown.isEmpty
            ? 'no page'
            : shown.length > 3
            ? '${shown.take(3).join(', ')} (+${shown.length - 3})'
            : shown.join(', ');
        out.writeln('- [${shown.isEmpty ? ' ' : 'x'}] `$name`: $where');
      }
      out.writeln();
    }
  }
  return out.toString().replaceAll(RegExp(r'\n+$'), '\n');
}

final _export = RegExp(
  r'''^export\s+'([^']+)'\s*(?:(show|hide)\s+([^;]+))?;''',
  multiLine: true,
);
final _declaration = RegExp(
  r'^(?:@\w+(?:\([^)]*\))?\s+)*'
  r'(?:(?:abstract|base|final|interface|sealed|mixin)\s+)*'
  r'(?:class|enum|mixin|typedef|extension type|extension)\s+([A-Za-z]\w*)',
  multiLine: true,
);
final _function = RegExp(
  '^(?!(?:import|export|part|library|class|enum|mixin|typedef|extension|'
  r'abstract|base|final|interface|sealed|const|var|late)\b)'
  r'[A-Za-z][\w<>?, ]*\s+([a-z]\w*)\s*(?:<[^>]*>)?\(',
  multiLine: true,
);
final _variable = RegExp(
  r'^(?:const|final|var)\s+(?:[\w<>?, ]+\s+)?([a-z]\w*)\s*=',
  multiLine: true,
);

/// Adds the public names [file] exports to [names] (name to source
/// folder), through its export directives; [from] is the file's own
/// declarations when a barrel exports it, filtered by show / hide.
void _exports(
  File file,
  Map<String, String> names, {
  required String? from,
  Set<String>? show,
  Set<String> hide = const {},
}) {
  final source = file.readAsStringSync();
  bool keep(String name) =>
      !name.startsWith('_') &&
      (show == null || show.contains(name)) &&
      !hide.contains(name);
  if (from != null) {
    final code = source.replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '');
    for (final pattern in [_declaration, _function, _variable]) {
      for (final match in pattern.allMatches(code)) {
        final name = match[1]!;
        if (keep(name)) names[name] = from;
      }
    }
  }
  for (final match in _export.allMatches(source)) {
    final uri = match[1]!;
    final list = {
      for (final name in (match[3] ?? '').split(','))
        if (name.trim().isNotEmpty) name.trim(),
    };
    final isShow = match[2] == 'show';
    final childShow = isShow ? {...list.where(keep)} : show?.difference(list);
    final childHide = isShow ? hide : {...hide, ...list};
    if (uri.startsWith('package:')) {
      // Another package's names: only through a show list.
      for (final name in childShow ?? const <String>{}) {
        names[name] = uri.substring('package:'.length).split('/').first;
      }
      continue;
    }
    final child = File('${file.parent.path}/$uri');
    final folder = RegExp('lib/src/([^/]+)/').firstMatch(child.path)?[1];
    _exports(
      child,
      names,
      from: folder ?? 'lib',
      show: childShow,
      hide: childHide,
    );
  }
}

/// [source] without its comments and string literals: a page uses a name
/// only in its code, not in prose it shows or a note about it.
String _code(String source) => source.replaceAll(
  // Left to right, so a quote in a comment or a `//` in a string is
  // theirs.
  RegExp(
    r"//[^\n]*|r?'''[\s\S]*?'''|"
    r'r?"""[\s\S]*?"""|'
    r"r?'(?:[^'\\\n]|\\.)*'|"
    r'r?"(?:[^"\\\n]|\\.)*"',
  ),
  '',
);
