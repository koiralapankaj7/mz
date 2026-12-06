import 'dart:convert';
import 'dart:js_interop';

import 'support/processing_workload.dart';

@JS('mzRunCollectionProcessing')
external set _run(JSFunction function);
@JS('performance.mark')
external void _mark(JSString name);

/// Registers a synchronous primitive JSON hook for separate CPU attribution.
void main() {
  _run = (() => jsonEncode(
    runCollectionProcessing(
      onBoundary: (count, scenario, phase, iteration, {required start}) {
        final boundary = start ? 'start' : 'end';
        _mark(
          'mz.collection.$count.$scenario.$phase.$iteration.$boundary'.toJS,
        );
      },
    ),
  ).toJS).toJS;
}
