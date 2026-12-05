import 'dart:convert';
import 'dart:io';

import 'support/processing_workload.dart';

/// VM smoke measurements of the same complete browser processing scenarios.
void main() {
  stdout.writeln(
    jsonEncode({
      ...runCollectionProcessing(warmupIterations: 1, measuredIterations: 5),
      'runtime': Platform.version,
      'scope': 'VM diagnostics only; no browser frame or heap acceptance',
    }),
  );
}
