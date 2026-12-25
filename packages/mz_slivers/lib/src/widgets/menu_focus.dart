/// @docImport 'package:mz_slivers/src/reorder/escape_handler.dart';
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Holds the keyboard focus of a menu, or of anything else that opens over the
/// app and takes the keys until it closes.
///
/// It takes the focus as it opens, from what opened it, which has the focus
/// again when it closes. A widget in it with `autofocus` gets it at once;
/// otherwise `Tab` or an arrow key goes to the first that can take it. The
/// arrow keys move through the menu on every platform, and move the caret in a
/// text field.
///
/// ```dart
/// OverlayEntry(
///   builder: (context) => MzMenuFocus(
///     child: Column(
///       children: [
///         TextButton(onPressed: copy, child: const Text('Copy')),
///         TextButton(onPressed: delete, child: const Text('Delete')),
///       ],
///     ),
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzEscapeHandler], which hears `Escape` for a menu.
class MzMenuFocus extends StatelessWidget {
  /// Creates an [MzMenuFocus] around [child], the menu.
  const MzMenuFocus({
    required this.child,
    super.key,
    this.node,
    this.autofocus = true,
  });

  /// The menu.
  final Widget child;

  /// The scope of the menu's focus, to follow or move it from outside. The
  /// menu makes its own without one.
  final FocusScopeNode? node;

  /// Whether the menu takes the focus as it opens. Defaults to `true`.
  final bool autofocus;

  // [WidgetsApp] binds the arrow keys to scrolling on the web, which would
  // scroll what is behind the menu.
  static const Map<ShortcutActivator, Intent> _arrowKeys = {
    SingleActivator(LogicalKeyboardKey.arrowUp): _MenuArrowIntent(.up),
    SingleActivator(LogicalKeyboardKey.arrowDown): _MenuArrowIntent(.down),
    SingleActivator(LogicalKeyboardKey.arrowLeft): _MenuArrowIntent(.left),
    SingleActivator(LogicalKeyboardKey.arrowRight): _MenuArrowIntent(.right),
  };

  @override
  Widget build(BuildContext context) => Actions(
    actions: {_MenuArrowIntent: _MenuArrowAction()},
    child: Shortcuts(
      shortcuts: _arrowKeys,
      includeSemantics: false,
      child: FocusScope(
        node: node,
        skipTraversal: true,
        child: autofocus ? _FocusOnMount(child: child) : child,
      ),
    ),
  );
}

// Gives the scope around it the focus once, as it is first built. The scope's
// own autofocus does nothing where the focus is already in the scope around it,
// as it is in the page that a key opens a menu on.
class _FocusOnMount extends StatefulWidget {
  const _FocusOnMount({required this.child});

  final Widget child;

  @override
  State<_FocusOnMount> createState() => _FocusOnMountState();
}

class _FocusOnMountState extends State<_FocusOnMount> {
  @override
  void initState() {
    super.initState();
    FocusScope.of(context, createDependency: false).requestFocus();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

// An arrow key in the menu: a DirectionalFocusIntent, unless the focus is
// in a text field.
class _MenuArrowIntent extends Intent {
  const _MenuArrowIntent(this.direction);

  final TraversalDirection direction;
}

// Runs the DirectionalFocusIntent action of the focused widget. A text field's
// own action for that intent does nothing (the app's text editing shortcuts,
// above the menu, move its caret), so in a text field this one is disabled and
// the key goes on to them.
class _MenuArrowAction extends Action<_MenuArrowIntent> {
  static (BuildContext, DirectionalFocusIntent, Action<DirectionalFocusIntent>)?
  _target(_MenuArrowIntent intent) {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null ||
        context.widget is EditableText ||
        context.findAncestorWidgetOfExactType<EditableText>() != null) {
      return null;
    }
    final directional = DirectionalFocusIntent(intent.direction);
    final action = Actions.maybeFind<DirectionalFocusIntent>(
      context,
      intent: directional,
    );
    if (action == null) return null;
    final enabled = action is ContextAction<DirectionalFocusIntent>
        ? action.isEnabled(directional, context)
        : action.isEnabled(directional);
    return enabled ? (context, directional, action) : null;
  }

  @override
  bool isEnabled(_MenuArrowIntent intent) => _target(intent) != null;

  @override
  bool consumesKey(_MenuArrowIntent intent) => switch (_target(intent)) {
    (_, final directional, final action)? => action.consumesKey(directional),
    null => false,
  };

  @override
  void invoke(_MenuArrowIntent intent) {
    if (_target(intent) case (final context, final directional, _)?) {
      Actions.invoke(context, directional);
    }
  }
}
