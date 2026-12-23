import 'package:mz_core/mz_core.dart';

void main() {
  const sanitizer = LogSanitizer(
    maxDepth: 4,
    maxNodes: 16,
    maxStringCodeUnits: 32,
    maxTotalCodeUnits: 128,
  );
  final source = <String, dynamic>{
    'message': 'password: hidden',
    'values': [1, true, null],
  };
  final result = sanitizer.sanitizeJson(source);
  if (result['message'] != 'password: ********' ||
      source['message'] != 'password: hidden') {
    throw StateError('Masking must preserve caller data');
  }
  source['cycle'] = source;
  try {
    sanitizer.sanitizeJson(source);
    throw StateError('Cyclic payload must be rejected');
  } on LogSanitizationException catch (error) {
    switch (error.issue) {
      case LogSanitizationIssue.cycle:
        // Standalone CLI reports verified rejection without printing payloads.
        // ignore: avoid_print
        print('Sensitive text masked; cyclic payload rejected safely');
      case LogSanitizationIssue.stringLimit ||
          LogSanitizationIssue.totalStringLimit ||
          LogSanitizationIssue.depthLimit ||
          LogSanitizationIssue.nodeLimit ||
          LogSanitizationIssue.unsupportedValue ||
          LogSanitizationIssue.nonStringKey ||
          LogSanitizationIssue.nonFiniteNumber:
        throw StateError('Expected the cycle reason');
    }
  }
  try {
    sanitizer.sanitizeText('x' * 33);
    throw StateError('Oversized text must be rejected');
  } on LogSanitizationException catch (error) {
    if (error.issue != LogSanitizationIssue.stringLimit) rethrow;
    // Standalone CLI reports rejection without printing the input.
    // ignore: avoid_print
    print('Oversized text rejected before transformation');
  }
}
