import 'package:flutter_test/flutter_test.dart';

/// Runs [body] with semantics on and turns them off as it ends, whether it
/// passes or fails.
///
/// Use it in place of `tester.ensureSemantics()`: Flutter checks that no
/// semantics handle is active as the test body ends, before the tear-downs
/// run, so a handle disposed through `addTearDown` fails the test, and one
/// disposed at the end of the body is left active by a failed expect,
/// which then reports a second failure.
Future<R> withSemantics<R>(
  WidgetTester tester,
  Future<R> Function() body,
) async {
  final handle = tester.ensureSemantics();
  try {
    return await body();
  } finally {
    handle.dispose();
  }
}
