import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Requests full screen for the whole document; a refusal (no user
/// gesture, an iframe without permission) leaves the window as it is.
void enter() {
  if (web.document.fullscreenElement != null) return;
  web.document.documentElement?.requestFullscreen().toDart.ignore();
}

/// Leaves full screen when the document is in it.
void exit() {
  if (web.document.fullscreenElement == null) return;
  web.document.exitFullscreen().toDart.ignore();
}
