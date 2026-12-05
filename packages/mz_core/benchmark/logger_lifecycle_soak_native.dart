import 'dart:convert';

import 'support/logger_lifecycle_soak.dart';

/// Verifies lifecycle completion natively; collection is measured in Chrome.
Future<void> main() async {
  final soak = LoggerLifecycleSoak();
  final result = await soak.run(25);
  // The standalone benchmark reports its verified cleanup counters.
  // ignore: avoid_print
  print(jsonEncode(result));
}
