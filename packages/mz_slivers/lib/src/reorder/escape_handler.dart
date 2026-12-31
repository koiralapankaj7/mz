import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Hears `Escape` before the focused widget does, for something under way that
/// has no focus of its own, such as a drag or a menu opened by the pointer.
///
/// Call [start] when it begins and [stop] when it ends. A press that
/// [onEscape] takes belongs to it until the key goes up, also after [stop]: its
/// repeats close nothing else. It is heard also when nothing has the focus.
final class MzEscapeHandler {
  /// Creates an [MzEscapeHandler] that does not listen yet.
  MzEscapeHandler(this.onEscape);

  /// Called when the key goes down. Returns whether the press was for this; it
  /// goes on to the focused widget otherwise.
  final ValueGetter<bool> onEscape;

  bool _active = false;
  bool _listening = false;
  bool _holdsPress = false;

  /// Listens for `Escape` from now on.
  void start() {
    _active = true;
    if (_listening) return;
    _listening = true;
    HardwareKeyboard.instance.addHandler(_onKeyWithoutFocus);
    FocusManager.instance.addEarlyKeyEventHandler(_onKeyBeforeFocus);
  }

  /// Takes no further press.
  void stop() {
    _active = false;
    _stopListening();
  }

  void _stopListening() {
    if (_active || _holdsPress || !_listening) return;
    _listening = false;
    HardwareKeyboard.instance.removeHandler(_onKeyWithoutFocus);
    FocusManager.instance.removeEarlyKeyEventHandler(_onKeyBeforeFocus);
  }

  // The focus manager drops every key while nothing has the focus.
  bool _onKeyWithoutFocus(KeyEvent event) =>
      FocusManager.instance.primaryFocus == null && _takes(event);

  KeyEventResult _onKeyBeforeFocus(KeyEvent event) =>
      _takes(event) ? .handled : .ignored;

  bool _takes(KeyEvent event) {
    if (event.logicalKey != .escape) return false;
    if (event is KeyDownEvent) {
      // [onEscape] may call [stop], which must not end this press.
      _holdsPress = _active;
      _holdsPress = _active && onEscape();
    }
    final takes = _holdsPress;
    if (event is KeyUpEvent) _holdsPress = false;
    _stopListening();
    return takes;
  }
}
