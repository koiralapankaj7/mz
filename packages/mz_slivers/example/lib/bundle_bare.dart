// The smallest MzSliver list, for the bundle-size check
// (tool/performance/bundle_size.py --package mz_sliver): a plain virtualised
// list with declared itemExtent and no opt-in features (no pinning, reorder,
// masonry, sectionDecoration, sectionSpacing, pacing, or itemReuse).
// What this build weighs is what a plain list costs an app; features an app
// never turns on must tree-shake out cleanly.

import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart';

void main() => runApp(
  Directionality(
    textDirection: TextDirection.ltr,
    child: CustomScrollView(
      slivers: [
        MzSliver.builder(
          itemCount: 1000,
          itemExtent: 48,
          itemBuilder: (_, i) => Text('Row $i'),
        ),
      ],
    ),
  ),
);
