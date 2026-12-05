@TestOn('browser')
library;

import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_sliver_example/custom_benchmark.dart' as benchmark;

@JS('mzRetainLifecycleControls')
external JSAny retainControls(JSNumber count);
@JS('mzReadLifecycleProbes')
external JSString readProbes();
@JS('mzReleaseLifecycleControls')
external void releaseControls();

void main() {
  testWidgets(
    'exported control hook returns bytes and preserves real buffers',
    (tester) async {
      final startup = benchmark.main();
      await tester.pump();
      await startup;
      expect(retainControls(8.toJS).dartify(), 524288);
      final retained = jsonDecode(readProbes().toDart) as Map<String, dynamic>;
      expect(retained['retained_control_count'], 8);
      expect(retained['retained_control_bytes'], 524288);
      expect(retained['retained_control_checksum'], 65536 * 36);
      releaseControls();
      final released = jsonDecode(readProbes().toDart) as Map<String, dynamic>;
      expect(released['retained_control_count'], 0);
      expect(released['retained_control_bytes'], 0);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );
}
