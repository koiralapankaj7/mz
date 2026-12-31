import 'dart:async';

import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';

/// Enables Flutter leak tracking across the entire `mz_hierarchy` test suite.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  LeakTesting.enable();
  LeakTesting.settings = LeakTesting.settings.withTrackedAll().withTracked(
    allNotDisposed: true,
  );
  await testMain();
}
