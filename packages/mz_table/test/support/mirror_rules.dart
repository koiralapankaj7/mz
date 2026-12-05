// The mirror rules of one tree of the package: its test folder mirrors its
// lib folder file by file. A test file sits in the folder of the library
// it tests and is named after it (`<folder>/<file>_test.dart`, or
// `<folder>/<file>_<topic>_test.dart` for one of several files of a large
// library), so the tests of a file are found next to its name. A test
// belongs to the library whose name is the longest one its own name starts
// with, wherever that library is: `table/mz_table_keys_<topic>_test` tests
// navigation/mz_table_keys, not table/mz_table, and must sit in
// navigation/. Shared test helpers live in support/, golden images in
// goldens/.
//
// The rules fail when:
//
//   * a test folder has no lib folder of the same path;
//   * a test file is named after no library, or after a library of
//     another folder;
//   * a library has no test file of its own and no entry (with its
//     reason) in `testedElsewhere`;
//   * a path of the tree names a migration leftover ([_leftovers]);
//   * a test names a test file that does not exist (`<folder>/mz_*_test`,
//     in a comment saying where something is pinned);
//   * a test finds a widget or render object by the name of a private
//     type the tree's lib no longer declares (such a finder finds nothing,
//     so a `findsNothing` passes for the wrong reason).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Words a lib/ or test/ path never holds: names left from the rebuild.
final _leftovers = RegExp(
  r'(^|[/_])(table2|ported|port|v2|legacy|1x|audit|failures)([/_.]|$)',
);

/// The Dart files under [root], relative to it, sorted; none under the
/// folders [skip] names (relative to [root]).
List<String> dartFiles(String root, {Set<String> skip = const {}}) =>
    Directory(root)
        .listSync(recursive: true)
        .whereType<File>()
        .map((f) => f.path.substring(root.length + 1).replaceAll(r'\', '/'))
        .where((p) => p.endsWith('.dart'))
        .where((p) => !skip.any((s) => p.startsWith('$s/')))
        .toList()
      ..sort();

String _folder(String path) =>
    path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';

String _name(String path) =>
    path.substring(path.lastIndexOf('/') + 1, path.length - '.dart'.length);

/// Whether [test] (a file name without `.dart`) is named after [lib].
bool _testsLib(String test, String lib) =>
    test == '${lib}_test' ||
    (test.startsWith('${lib}_') && test.endsWith('_test'));

/// The library [test] (a path under the test root) tests: of the libraries
/// its name is named after, the one with the longest name, in any folder;
/// null when it is named after none. Two libraries of one name in two
/// folders are told apart by the test's folder.
String? _libOf(String test, List<String> lib) {
  final name = _name(test);
  String? best;
  for (final l in lib) {
    if (!_testsLib(name, _name(l))) continue;
    if (best == null ||
        _name(l).length > _name(best).length ||
        (_name(l) == _name(best) && _folder(l) == _folder(test))) {
      best = l;
    }
  }
  return best;
}

/// The mirror tests of one tree.
///
/// [libRoot] and [testRoot] are the tree's folders (`lib/src`, `test`);
/// [skip] are folders under both that belong to another tree. [barrels]
/// are the public libraries the tree's leftover check covers (relative to
/// `lib/`). [rootFiles] are the files
/// at the root of [testRoot]; [ownFolders] the test folders that mirror
/// no lib folder.
void mirrorTests({
  required String libRoot,
  required String testRoot,
  required Set<String> rootFiles,
  required Map<String, String> testedElsewhere,
  Set<String> skip = const {},
  Set<String> barrels = const {},
  Set<String> ownFolders = const {'support', 'goldens'},
}) {
  final lib = dartFiles(libRoot, skip: skip);
  final tests = dartFiles(testRoot, skip: skip);
  final libFolders = lib.map(_folder).toSet();

  test('every test folder mirrors a lib/src folder', () {
    final stray = {
      for (final t in tests)
        if (_folder(t).isNotEmpty &&
            !ownFolders.contains(_folder(t).split('/').first) &&
            !libFolders.contains(_folder(t)))
          _folder(t),
    };
    expect(stray, isEmpty, reason: 'test folders without a lib/src folder');
  });

  test('the root of test/ holds only the package-wide checks', () {
    final root = [
      for (final t in tests)
        if (_folder(t).isEmpty &&
            !rootFiles.contains(t) &&
            _libOf(t, lib) == null)
          t,
    ];
    expect(root, isEmpty, reason: 'move these next to their library');
  });

  test('test/support/ holds helpers, not tests', () {
    final misplaced = [
      for (final t in tests)
        if (t.startsWith('support/') && t.endsWith('_test.dart')) t,
    ];
    expect(misplaced, isEmpty);
  });

  final mirrored = [
    for (final t in tests)
      if (_folder(t).isEmpty
          ? !rootFiles.contains(t)
          : !ownFolders.contains(_folder(t).split('/').first))
        t,
  ];

  test('every test file is named after a library of its folder', () {
    final orphans = [
      for (final t in mirrored)
        if (_libOf(t, lib) == null) t,
    ];
    expect(orphans, isEmpty, reason: 'tests named after no library');
    final misplaced = [
      for (final t in mirrored)
        if (_libOf(t, lib) case final l? when _folder(l) != _folder(t))
          '$t tests $l',
    ];
    expect(misplaced, isEmpty, reason: "move these to their library's folder");
  });

  test('every library has a test file, or says where it is tested', () {
    final tested = {for (final t in mirrored) ?_libOf(t, lib)};
    final untested = [
      for (final l in lib)
        if (!testedElsewhere.containsKey(l) && !tested.contains(l)) l,
    ];
    expect(untested, isEmpty, reason: 'libraries without a test file');
    final stale = [
      for (final l in testedElsewhere.keys)
        if (!lib.contains(l) || tested.contains(l)) l,
    ];
    expect(stale, isEmpty, reason: 'entries to remove from testedElsewhere');
  });

  test('no path names a migration leftover', () {
    String relative(String path, String root) =>
        path.replaceAll(r'\', '/').substring(root.length + 1);
    final paths = [
      for (final p in barrels) 'lib/$p',
      for (final p in lib) 'lib/src/$p',
      for (final t in tests) 'test/$t',
      for (final f in Directory(testRoot).listSync(recursive: true))
        if (f is Directory &&
            !skip.any(
              (s) =>
                  relative(f.path, testRoot) == s ||
                  relative(f.path, testRoot).startsWith('$s/'),
            ))
          'test/${relative(f.path, testRoot)}',
    ];
    expect(paths.where(_leftovers.hasMatch), isEmpty);
  });

  final sources = {
    for (final t in tests) t: File('$testRoot/$t').readAsStringSync(),
  };

  test('every test file a test names exists', () {
    final missing = [
      for (final MapEntry(key: t, value: text) in sources.entries)
        for (final m in RegExp(
          r'(?<![\w/.])(?:test/)?((?:[a-z0-9_]+/)+mz_\w+_test)(?:\.dart)?\b',
        ).allMatches(text))
          // A `legacy/...` path is where a test was ported from: the 1.x
          // tests, deleted at stage 9 of the rebuild, in git history.
          if (!m[1]!.startsWith('legacy/') &&
              !File('$testRoot/${m[1]}.dart').existsSync())
            '$t: ${m[1]}',
    ];
    expect(missing, isEmpty, reason: 'point these at the real test file');
  });

  test('every private type a test finds by name is in lib/', () {
    final declared = {
      for (final f in [
        for (final p in barrels) 'lib/$p',
        for (final p in lib) '$libRoot/$p',
      ])
        for (final m in RegExp(
          r'class\s+(_\w+)',
        ).allMatches(File(f).readAsStringSync()))
          m[1]!,
    };
    final missing = [
      for (final MapEntry(key: t, value: text) in sources.entries)
        for (final m in RegExp(
          r"'(_(?:\w*Mz|Raw|Render)\w*)(?:<[^']*>)?'",
        ).allMatches(text))
          if (!declared.contains(m[1])) '$t: ${m[1]}',
    ];
    expect(missing, isEmpty, reason: 'the finder would find nothing');
  });
}
