import 'package:flutter/material.dart';
import 'package:mz_sliver_example/pinned_list_lab.dart';

/// The original pinned-section lab ported from the stash demo
/// (`lib/pinned_list_lab.dart`, mapped in the package's SOURCE.md): list,
/// grid, masonry and tree layouts over a region / country / city / person
/// hierarchy with nested pins and a dialog with every reorder option.
///
/// It keeps its own toolbar and styling, as ported.
class PinnedLabPage extends StatelessWidget {
  /// Creates the page.
  const PinnedLabPage({super.key});

  @override
  Widget build(BuildContext context) => const PinnedListLab();
}
