import 'package:flutter/widgets.dart';
import 'package:mz_table_example/shell/gallery_entry.dart';

/// What the shell tells the page it shows: which catalog entry it is (for
/// the code view) and whether the page fills the window.
class GalleryFrame extends InheritedWidget {
  const GalleryFrame({
    required this.entry,
    required this.fullscreen,
    required this.onFullscreenChanged,
    required super.child,
    super.key,
  });

  /// The page's catalog entry.
  final GalleryEntry entry;

  /// Whether the navigation, app bar and page intro are hidden so the
  /// demo fills the window.
  final bool fullscreen;

  /// Turns full screen on or off.
  final ValueChanged<bool> onFullscreenChanged;

  /// The frame around [context]; null for a page built outside the shell.
  static GalleryFrame? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GalleryFrame>();

  @override
  bool updateShouldNotify(GalleryFrame oldWidget) =>
      entry != oldWidget.entry || fullscreen != oldWidget.fullscreen;
}
