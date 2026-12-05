import 'dart:async';

import '../flutter_test_config.dart' as suite;

/// The suite's set-up without the leak tracker, which records every object
/// made and would slow the times these tests measure.
Future<void> testExecutable(FutureOr<void> Function() testMain) =>
    suite.runSuite(testMain, trackLeaks: false);
