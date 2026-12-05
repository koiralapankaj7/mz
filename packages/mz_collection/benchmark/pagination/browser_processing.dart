// The diagnostic protocol is consumed by the isolated Chrome runner.
// ignore_for_file: avoid_print
import 'dart:convert';

import 'workload.dart';

/// Runs real recovered request/store application with bounded storage.
Future<void> main() async {
  final results = <Map<String, Object>>[];
  for (final size in [1, 50, 5000]) {
    results.add(await runProcessingWorkload(pageSize: size));
  }
  print(
    jsonEncode({
      'workload': 'pagination-request-processing',
      'architecture': 'recovered-paginator-default-store',
      'results': results,
      'remaining_operations': 0,
      'scope':
          'bounded original request/store processing; no frame or heap proof',
    }),
  );
}
