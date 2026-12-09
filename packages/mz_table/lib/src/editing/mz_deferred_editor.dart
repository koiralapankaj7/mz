import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show kPrimaryButton, kTouchSlop;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

/// Signature for callbacks that build the active editor of an
/// [MzDeferredEditor].
///
/// The returned widget attaches [focusNode] so that it receives focus as soon
/// as it mounts.
typedef MzDeferredEditorBuilder = Widget Function(
  BuildContext context,
  FocusNode focusNode,
);

/// An editable cell widget that renders a lightweight display until focused or
/// tapped, then mounts a full editor in its place.
///
/// Heavy text input widgets mount many elements, gesture recognizers, and text
/// editing state even when idle. In large grids where only one cell can hold
/// the caret at a time, deferring editor mounting keeps idle cells lightweight.
///
/// The [focusNode] is attached to a [Focus] wrapping either [display] or
/// [editor]. Tab traversal, calling [FocusNode.requestFocus], or tapping with
/// the primary pointer button (moving at most [kTouchSlop]) activates the cell;
/// secondary and middle clicks do not. When [focusNode] gains focus, [editor]
/// mounts with an internal child [FocusNode] that requests focus upon
/// attachment, opening the text input connection cleanly. While editing,
/// [focusNode] keeps [FocusNode.hasFocus] and sets [FocusNode.skipTraversal] to
/// `true` so Tab advances to the next cell, while pressing Escape triggers
/// [DismissIntent] to unfocus the cell and return to [display].
///
/// The active editor is wrapped in a dedicated [Semantics] container node that
/// unmounts together with the editor.
///
/// Edited state is best stored outside this widget (for example in a
/// [TextEditingController] owned by the parent) so both [display] and [editor]
/// read the same value. The activating tap does not position the caret at the
/// tap point; the mounted editor applies its default focus selection.
///
/// ```dart
/// MzDeferredEditor(
///   display: (context) => Text(controller.text),
///   editor: (context, focusNode) => EditableText(
///     controller: controller,
///     focusNode: focusNode,
///     style: DefaultTextStyle.of(context).style,
///     cursorColor: const Color(0xFF000000),
///     backgroundCursorColor: const Color(0xFFFFFFFF),
///   ),
/// )
/// ```
///
/// See also:
///
///  * [EditableText], a text editor commonly deferred with this widget.
class MzDeferredEditor extends StatefulWidget {
  /// Creates an [MzDeferredEditor] that defers mounting [editor] until
  /// activated.
  const MzDeferredEditor({
    required this.display,
    required this.editor,
    super.key,
    this.focusNode,
    this.enabled = true,
    this.mouseCursor,
    this.onEditingChanged,
  });

  /// Builder for the lightweight widget shown while the cell is not editing.
  final WidgetBuilder display;

  /// Builder for the active editor widget mounted when the cell gains focus.
  ///
  /// The returned widget attaches the provided [FocusNode] so focus transfers
  /// immediately on mount.
  final MzDeferredEditorBuilder editor;

  /// The focus node representing this cell.
  ///
  /// Retains [FocusNode.hasFocus] while either [display] or the child [editor]
  /// is focused. When `null`, an internal [FocusNode] is created and disposed
  /// automatically; when supplied externally, the caller owns its lifecycle.
  final FocusNode? focusNode;

  /// Whether the cell can take focus and activate the editor on tap.
  ///
  /// Defaults to `true`. Changing this to `false` while the editor is mounted
  /// unfocuses the cell and unmounts the editor.
  final bool enabled;

  /// The mouse cursor displayed over [display] while inactive.
  ///
  /// When `null`, no [MouseRegion] is inserted.
  final MouseCursor? mouseCursor;

  /// Callback called with `true` when [editor] mounts and `false` when it
  /// unmounts.
  ///
  /// If this widget is disposed while editing, the `false` notification is
  /// scheduled as a post-frame callback.
  final ValueChanged<bool>? onEditingChanged;

  @override
  State<MzDeferredEditor> createState() => _MzDeferredEditorState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(ObjectFlagProperty<WidgetBuilder>.has('display', display))
      ..add(ObjectFlagProperty<MzDeferredEditorBuilder>.has('editor', editor))
      ..add(DiagnosticsProperty('focusNode', focusNode, defaultValue: null))
      ..add(FlagProperty('enabled', value: enabled, ifFalse: 'disabled'))
      ..add(DiagnosticsProperty('mouseCursor', mouseCursor, defaultValue: null))
      ..add(
        ObjectFlagProperty<ValueChanged<bool>>.has(
          'onEditingChanged',
          onEditingChanged,
        ),
      );
  }
}

class _MzDeferredEditorState extends State<MzDeferredEditor> {
  FocusNode? _ownedNode;
  FocusNode? _editorNode;

  // Whether the editor is mounted: the cell's focus as last heard, as Focus
  // keeps its last primary focus to notify onFocusChange.
  bool _editing = false;
  int? _pointer;
  Offset _downAt = Offset.zero;

  FocusNode get _node =>
      widget.focusNode ??
      (_ownedNode ??= FocusNode(debugLabel: 'MzDeferredEditor'));

  // The editor's node, a child of _node; created lazily at the first edit so an
  // idle cell allocates only its own node.
  FocusNode get _editor =>
      _editorNode ??= FocusNode(debugLabel: 'MzDeferredEditor.editor');

  @override
  void initState() {
    super.initState();
    _node.addListener(_handleNodeFocus);
    if (widget.enabled && _node.hasFocus) {
      _editing = true;
      _editor.requestFocus();
    }
  }

  @override
  void didUpdateWidget(MzDeferredEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _ownedNode)?.removeListener(_handleNodeFocus);
      if (widget.focusNode != null) {
        _ownedNode?.dispose();
        _ownedNode = null;
      }
      _node.addListener(_handleNodeFocus);
      if (!_editing && widget.enabled && _node.hasFocus) {
        _editing = true;
        _editor.requestFocus();
      }
    }
    // A disabled cell does not keep its editor: losing focus unmounts it.
    if (_editing && !widget.enabled) _node.unfocus();
  }

  @override
  void dispose() {
    final onEditingChanged = _editing ? widget.onEditingChanged : null;
    _editing = false;
    _node.removeListener(_handleNodeFocus);
    _ownedNode?.dispose();
    _editorNode?.dispose();
    super.dispose();
    if (onEditingChanged != null) {
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => onEditingChanged(false),
      );
    }
  }

  void _handleNodeFocus() {
    if (_editing) {
      if (!_node.hasFocus) {
        setState(() => _editing = false);
        widget.onEditingChanged?.call(false);
      } else if (_node.hasPrimaryFocus) {
        // Focus given back to the cell itself belongs to its editor.
        _editor.requestFocus();
      }
      return;
    }
    if (!_node.hasFocus || !widget.enabled) return;
    setState(() => _editing = true);
    // The editor's node is not in the tree yet: it takes the focus as the
    // editor attaches it, in this build.
    _editor.requestFocus();
    widget.onEditingChanged?.call(true);
  }

  void _handlePointerDown(PointerDownEvent event) {
    // Only the primary button taps, as with TapGestureRecognizer.onTap: a
    // secondary click (often a context menu) or a middle click does not
    // start editing. The up event carries no buttons, so filter here.
    if (event.buttons & kPrimaryButton == 0) return;
    _pointer = event.pointer;
    _downAt = event.position;
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    if ((event.position - _downAt).distance <= kTouchSlop && widget.enabled) {
      _node.requestFocus();
    }
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (event.pointer == _pointer) _pointer = null;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(FlagProperty('editing', value: _editing, ifTrue: 'editing'));
  }

  @override
  Widget build(BuildContext context) {
    if (_editing) {
      return Shortcuts(
        includeSemantics: false,
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
        },
        child: Actions(
          actions: {
            DismissIntent: CallbackAction<DismissIntent>(
              onInvoke: (_) {
                _node.unfocus();
                return null;
              },
            ),
          },
          child: Focus(
            focusNode: _node,
            skipTraversal: true,
            includeSemantics: false,
            // The editor's semantics node leaves with it. Merged into an
            // enclosing node, the text field would turn that node back into
            // the display, and the web engine replaces the DOM element of a
            // node whose role changes without moving DOM focus off it first:
            // focus falls to the page and leaves the Flutter view.
            child: Semantics(
              container: true,
              child: widget.editor(context, _editor),
            ),
          ),
        ),
      );
    }
    Widget display = Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _handlePointerDown,
      onPointerUp: _handlePointerUp,
      onPointerCancel: _handlePointerCancel,
      child: widget.display(context),
    );
    if (widget.mouseCursor case final cursor?) {
      display = MouseRegion(cursor: cursor, child: display);
    }
    return Focus(
      focusNode: _node,
      canRequestFocus: widget.enabled,
      skipTraversal: false,
      child: display,
    );
  }
}
