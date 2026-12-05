import 'dart:convert';
import 'dart:js_interop';

import 'support/logger_lifecycle_soak.dart';

@JS('mzRunLifecycleSoak')
external set _run(JSFunction function);
@JS('mzReadLifecycleProbes')
external set _read(JSFunction function);
@JS('mzRetainLifecycleControls')
external set _retain(JSFunction function);
@JS('mzReleaseLifecycleControls')
external set _release(JSFunction function);

/// Exposes primitive-only commands to the isolated Chrome heap runner.
void main() {
  final soak = LoggerLifecycleSoak();
  _run =
      ((JSNumber count) => soak
              .run(count.toDartInt)
              .then((result) => jsonEncode(result).toJS)
              .toJS)
          .toJS;
  _read = (() => jsonEncode(soak.readProbes()).toJS).toJS;
  _retain =
      ((JSNumber count) => soak.retainControls(count.toDartInt).toJS).toJS;
  _release = soak.releaseControls.toJS;
}
