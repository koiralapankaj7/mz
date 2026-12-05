import 'dart:convert';
import 'dart:js_interop';

import 'support/collection_lifecycle_soak.dart';

@JS('mzRunLifecycleSoak')
external set _run(JSFunction function);
@JS('mzReadLifecycleProbes')
external set _read(JSFunction function);
@JS('mzRetainLifecycleControls')
external set _retain(JSFunction function);
@JS('mzReleaseLifecycleControls')
external set _release(JSFunction function);

/// Reuses primitive-only CDP hooks without exposing tracked owner objects.
void main() {
  final soak = CollectionLifecycleSoak();
  _run =
      ((JSNumber count) => soak
              .run(count.toDartInt)
              .then((value) => jsonEncode(value).toJS)
              .toJS)
          .toJS;
  _read = (() => jsonEncode(soak.readProbes()).toJS).toJS;
  _retain =
      ((JSNumber count) => soak.retainControls(count.toDartInt).toJS).toJS;
  _release = soak.releaseControls.toJS;
}
