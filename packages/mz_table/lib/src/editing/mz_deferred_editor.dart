import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show kPrimaryButton, kTouchSlop;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

/// Builds the editor of an [MzDeferredEditor]. Pass [focusNode] to the
/// editor's text field: it takes the focus as it mounts.
typedef MzDeferredEditorBuilder = Widget Function(
  BuildContext context,
  FocusNode focusNode,
);

/// An editable cell that shows a lightweight display until it is focused or
/// tapped, then mounts the editor in its place.
///
/// A `TextField` mounts dozens of elements, a render editable, gesture
/// recognizers and cursor state. Grids of editable cells mount hundreds of
/// them, though only one can hold the caret. This widget mounts the editor for
/// the active cell only.
///
/// [focusNode] is the cell's node, on a [Focus] around the display or the
/// editor, so tab traversal, `focusNode.requestFocus()` and taps of the
/// primary button (moving at most [kTouchSlop]) all reach the cell; a
/// secondary or middle click does not. Once [focusNode] gains focus the
/// editor mounts with a node of its own, a child of [focusNode], which
/// takes the focus as it attaches (as a [FocusNode.requestFocus] made
/// before a node is in the tree does), so the editor sees a regular focus
/// gain and opens its text input connection. [focusNode] keeps the focus
/// ([FocusNode.hasFocus]) while the editor has it, and the display returns
/// when the focus leaves the cell. While editing, [focusNode] is left out
/// of traversal ([FocusNode.skipTraversal]): Tab moves from the editor to
/// the next cell; focus given back to [focusNode] itself goes on to the
/// editor.
///
/// The editor sits in a semantics node of its own (a container), which
/// leaves with it.
///
/// Keep the edited value outside this widget (for example in a
/// `TextEditingController` owned by the caller) so both builders read it.
/// The tap that activates the cell does not place the caret at the pointer;
/// the editor applies its default selection when it gains focus.
///
/// See also:
///
///  * [EditableText], the editor this widget defers.
class MzDeferredEditor extends StatefulWidget {
  /// Creates a cell that defers mounting [editor] until activated.
  const MzDeferredEditor({
    required this.display,
    required this.editor,
    super.key,
    this.focusNode,
    this.enabled = true,
    this.mouseCursor,
    this.onEditingChanged,
  });

  /// Builds the content shown while the cell is not being edited.
  final WidgetBuilder display;

  /// Builds the editor; it must attach the given focus node.
  final MzDeferredEditorBuilder editor;

  /// The cell's focus node: it has the focus while the display or the editor
  /// does (the editor's own node is its child). Created and owned
  /// internally when null.
  final FocusNode? focusNode;

  /// Whether the cell can take focus and taps activate the editor.
  ///
  /// Turning it off while the editor is mounted takes focus away from the
  /// editor, which then leaves.
  final bool enabled;

  /// Cursor shown over the display. No mouse region is inserted when null.
  final MouseCursor? mouseCursor;

  /// Called with `true` when the editor mounts and `false` when it leaves.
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

  /// Whether the editor is mounted: the cell's focus as last heard, as
  /// `Focus` keeps its last primary focus to tell `onFocusChange`.
  bool _editing = false;
  int? _pointer;
  Offset _downAt = Offset.zero;

  FocusNode get _node =>
      widget.focusNode ??
      (_ownedNode ??= FocusNode(debugLabel: 'MzDeferredEditor'));

  /// The editor's node, a child of [_node]; made at the first edit, so an
  /// idle cell holds no node but its own.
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
