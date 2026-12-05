import 'dart:convert';
import 'dart:io';

import 'workload.dart';

Future<void> main() async {
  final results = <Map<String, Object>>[];
  for (final size in [1, 50, 5000]) {
    results.add(await runProcessingWorkload(pageSize: size));
  }
  stdout.writeln(
    jsonEncode({
      'workload': 'pagination-request-processing',
      'architecture': 'recovered-paginator-default-store',
      'sdk': Platform.version,
      'results': results,
      'remaining_operations': 0,
      'scope':
          'bounded original request/store processing; no frame or heap proof',
    }),
  );
}
