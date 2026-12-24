import 'package:flutter/widgets.dart';

/// Asks what is open beside a list or table, such as the detail of one of its
/// rows, to close.
///
/// A list or table that has the focus sends this to the [Actions] around it
/// when the user presses `Escape`, after a menu, an edit and a drag of its own
/// and before it clears its selection. It leaves its selection alone while the
/// [Action] found there is enabled. An action that does not consume the key
/// ([Action.consumesKey]) is not invoked, and the key goes on to the widgets
/// around.
final class MzDismissIntent extends Intent {
  /// Creates an [MzDismissIntent].
  const MzDismissIntent();

  /// Whether the action around [context] takes `Escape`, or `null` when there
  /// is none or it has nothing to close.
  static bool? takesKey(BuildContext context) {
    const intent = MzDismissIntent();
    final action = Actions.maybeFind<MzDismissIntent>(context);
    return action != null && action.isEnabled(intent)
        ? action.consumesKey(intent)
        : null;
  }
}
