// test/ mirrors lib/src file by file, by mz_table's mirror rules
// (mz_table/test/support/mirror_rules.dart, shared with it).

import '../../mz_table/test/support/mirror_rules.dart';

/// Files at the root of test/: the package-wide checks (lib/, the
/// README's snippet, the skill's reference, the goldens) and the test config.
const _rootFiles = {
  'flutter_test_config.dart',
  'golden_test.dart',
  'lib_hygiene_test.dart',
  'lib_mirror_test.dart',
  'lib_size_test.dart',
  'readme_quick_start_test.dart',
  'skill_test.dart',
};

/// Libraries with no test file of their own, and where they are tested:
/// the parts of the renderer and of the element that work only inside an
/// `MzSliver`. Remove an entry when the library gets a test file.
const _testedElsewhere = <String, String>{
  'layout/item_places.dart': 'layout/mz_sliver_layout_grid_test',
  'render/mz_item_box_render.dart': 'reorder/reorderable_item_test',
  'render/render_parent_data.dart': 'render/render_mz_sliver_keep_alive_test',
  'sentinel.dart': 'reorder/config_test',
  'widgets/focus_hand_off.dart': 'render/render_mz_sliver_focus_test',
  'widgets/mz_keep_alive_mixin.dart': 'render/render_mz_sliver_keep_alive_test',
  'widgets/row_keeper.dart': 'widgets/mz_sliver_element_parking_test',
};

/// The test folders that mirror no lib folder: the helpers, the golden
/// images, the real-world stateful scenario / chaos suites, and the timing
/// diagnostics, which run with their own test config (no leak tracker) and
/// the `perf` tag.
const _ownFolders = {'support', 'goldens', 'perf', 'scenarios'};

void main() => mirrorTests(
  libRoot: 'lib/src',
  testRoot: 'test',
  rootFiles: _rootFiles,
  testedElsewhere: _testedElsewhere,
  barrels: const {'mz_slivers.dart'},
  ownFolders: _ownFolders,
);
