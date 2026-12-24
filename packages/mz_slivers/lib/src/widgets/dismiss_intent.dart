import 'package:flutter/widgets.dart';

/// Asks what is open beside a list or table, such as the detail of one of its
/// rows, to close.
///
/// `Escape` closes the nearest thing around the focus, and one per press. A
/// list or table that has the focus sends this to the [Actions] around it,
/// after a menu, an edit and a drag of its own and before it clears its
/// selection. An action that does not consume the key ([Action.consumesKey])
/// is not invoked, and the key goes on to the widgets around.
///
/// A menu or dialog is closed by its own [DismissAction] for [DismissIntent]:
/// one in a row before anything of the list, and one around the list after the
/// selection of the list and before what is open beside the menu or dialog. One
/// that only its buttons close ([ModalRoute.barrierDismissible]) keeps the key
/// from what is behind it.
///
/// For an overlay of your own, use a [DismissAction] that is enabled while the
/// overlay is open. Other actions for [DismissIntent] do not tell whether they
/// have something to close, and are passed over.
final class MzDismissIntent extends Intent {
  /// Creates an [MzDismissIntent].
  const MzDismissIntent();

  /// Whether `Escape` closes something by [dismiss] before the list or table of
  /// [context] clears its selection.
  ///
  /// It is `false` when what is open leaves the key to the widgets around, and
  /// `null` when nothing comes before the selection.
  static bool? takesKey(BuildContext context) => switch (_nearest(context)) {
    (final action, final intent) => action.consumesKey(intent),
    null => null,
  };

  /// Whether a menu or dialog is open that something inside the list or table
  /// of [context] opened, and that holds the focus.
  static bool isOpenInside(BuildContext context) =>
      _nearest(context)?.$2 is DismissIntent;

  /// Closes what [takesKey] found. Returns whether there was something.
  static bool dismiss(BuildContext context) {
    final nearest = _nearest(context);
    if (nearest == null) return false;
    final (action, intent) = nearest;
    if (!action.consumesKey(intent)) return false;
    Actions.of(context).invokeAction(action, intent, context);
    return true;
  }

  // What to close before the selection of the list or table of [context]: the
  // nearest thing around the focus, unless that is a menu or dialog around the
  // list.
  static (Action<Intent>, Intent)? _nearest(BuildContext context) {
    (Action<Intent>, Intent)? nearest;
    bool visit(Element element) {
      if (element.widget case Actions(:final actions)) {
        const beside = MzDismissIntent();
        const own = DismissIntent();
        if (actions[MzDismissIntent] case final action?
            when action.isEnabled(beside)) {
          nearest = (action, beside);
          return false;
        }
        if (actions[DismissIntent] case final DismissAction action) {
          if (action.isEnabled(own)) {
            if (_isInside(element, context)) nearest = (action, own);
            return false;
          }
          // A dialog that only its buttons close covers what is behind it. An
          // overlay in its content that is closed now covers nothing.
          if (ModalRoute.of(element) case PopupRoute(:final subtreeContext?)
              when !_isInside(element, subtreeContext)) {
            return false;
          }
        }
      }
      return true;
    }

    (FocusManager.instance.primaryFocus?.context ?? context)
        .visitAncestorElements(visit);
    return nearest;
  }

  static bool _isInside(Element element, BuildContext context) {
    var isInside = false;
    element.visitAncestorElements((ancestor) {
      isInside = identical(ancestor, context);
      return !isInside;
    });
    return isInside;
  }
}
