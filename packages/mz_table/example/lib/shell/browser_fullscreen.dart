import 'package:mz_table_example/shell/browser_fullscreen_stub.dart'
    if (dart.library.js_interop) 'package:mz_table_example/shell/browser_fullscreen_web.dart'
    as platform;

/// The browser's own full screen (web only; does nothing elsewhere, where
/// the gallery's full screen just fills the window).
abstract final class BrowserFullscreen {
  /// Asks the browser to show the page full screen. Must run inside a
  /// user gesture (a button press), or the browser ignores it.
  static void enter() => platform.enter();

  /// Leaves the browser's full screen when it is on.
  static void exit() => platform.exit();
}
