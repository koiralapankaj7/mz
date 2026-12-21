// test/ mirrors lib/src file by file, by the rules of
// test/support/mirror_rules.dart.

import 'support/mirror_rules.dart';

/// Files at the root of test/: the package-wide checks (lib/, the
/// README's snippets, the bundled skill), the test-port ledger's check and
/// the test config.
const _rootFiles = {
  'flutter_test_config.dart',
  'ledger_test.dart',
  'lib_dartdoc_test.dart',
  'lib_diagnostics_test.dart',
  'lib_hygiene_test.dart',
  'lib_mirror_test.dart',
  'lib_size_test.dart',
  'readme_test.dart',
  'skill_test.dart',
};

/// Libraries with no test file of their own, and where they are tested.
/// Remove an entry when the library gets a test file.
const _testedElsewhere = <String, String>{};

void main() => mirrorTests(
  libRoot: 'lib/src',
  testRoot: 'test',
  rootFiles: _rootFiles,
  testedElsewhere: _testedElsewhere,
  barrels: const {
    'extension.dart',
    'material.dart',
    'mz_table.dart',
    'timeline.dart',
    'timeline_material.dart',
  },
  ownFolders: const {'support', 'goldens', 'scenarios'},
);
