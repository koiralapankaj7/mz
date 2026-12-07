/// @docImport 'package:material_ui/material_ui.dart';
/// @docImport 'package:mz_table/src/clipboard/mz_table_clipboard.dart';
/// @docImport 'package:mz_table/src/material/mz_table_material_context_menu.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column_menu.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/navigation/mz_table_keys.dart';
import 'package:mz_table/src/rows/mz_row_gestures.dart';
import 'package:mz_table/src/rows/mz_row_swiping.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart'
    show mzTableMenuPresence;
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_slots.dart';

/// Builds a table's context menu for [details]: the app's menu widget,
/// shown in the overlay of the table's one [RawMenuAnchor].
typedef MzTableContextMenuBuilder = Widget Function(
  BuildContext context,
  MzTableContextMenuDetails details,
);

/// What a table's context menu is for: the row and cell it was opened on
/// and where, with the table's own actions for it.
///
/// Follows `EditableText`'s `contextMenuBuilder` details
/// (`EditableTextState`): the anchor to place the menu at and the actions
/// the field offers (copy), as plain values. The menu is the app's widget
/// in the overlay of the table's one [RawMenuAnchor] (R9): opened by a
/// secondary tap or a long press on a row, or by the menu key (and
/// Shift+F10) at the focused cell.
@immutable
class MzTableContextMenuDetails {
  /// The menu of row [index] (cell [cell]), anchored at [anchor].
  const MzTableContextMenuDetails({
    required this.anchor,
    required this.index,
    required this.hide,
    this.rowKey,
    this.cell,
    this.copy,
    this.rowActions = const [],
    this.animation = kAlwaysCompleteAnimation,
  });

  /// Where to show the menu, in global coordinates: the pointer, or the
  /// focused cell's center for the menu key.
  final Offset anchor;

  /// The row's index into the table's delegate as the menu builds: rows
  /// that move under the open menu move it, and a gone row closes the menu.
  /// An entry that acts later finds its record by [rowKey], as the table's
  /// own entries do.
  final int index;

  /// The row's key, when the delegate names rows.
  final Object? rowKey;

  /// The cell the menu was opened on, or null for the row.
  final MzTableVicinity? cell;

  /// Closes the menu.
  final VoidCallback hide;

  /// Copies the selected cells (or the row), when the table has a
  /// clipboard (`MzTableClipboard`).
  final VoidCallback? copy;

  /// The row's swipe actions (`MzSliverTable.rowSwiping`), which the
  /// mouse and the keyboard reach through the menu; each runs with
  /// [index].
  final List<MzSwipeAction> rowActions;

  /// The menu's open and close animation: from 0 to 1 as it opens
  /// (`MzSliverTable.contextMenuAnimationStyle`), back to 0 as it closes.
  /// The table fades the menu with it; a panel may run its own reveal
  /// (`MzTableMaterialContextMenu.popup` grows as a popup menu does).
  final Animation<double> animation;

  @override
  String toString() =>
      'MzTableContextMenuDetails($index, ${cell?.column}, $anchor)';
}

/// The table's own context menu of a row, in the widgets layer: Copy
/// (with [MzTableClipboard]; labeled [MzTableLocalizations.copy]), the
/// row's swipe actions ([MzTableContextMenuDetails.rowActions]), then the
/// app's [sections], a line between each group, in a panel of the table's
/// colours at the menu's anchor (moved in to fit, as
/// [DesktopTextSelectionToolbarLayoutDelegate] places a desktop toolbar).
///
/// ```dart
/// MzTable.builder(
///   rowCount: orders.length,
///   rowKey: (i) => orders[i].id,
///   columns: columns,
///   clipboard: const MzTableClipboard(),
///   contextMenuBuilder: (context, details) => MzTableContextMenu(
///     details: details,
///     sections: [
///       [
///         ContextMenuButtonItem(
///           label: 'Open',
///           // By the row's key: rows may move under the open menu.
///           onPressed: () => open(orderById[details.rowKey]!),
///         ),
///       ],
///     ],
///   ),
/// )
/// ```
///
/// The first enabled entry takes the focus and the arrows move it; Enter
/// or Space chooses, and a chosen entry closes the menu, then runs. Escape
/// and a tap outside close it (over a barrier, as the 1.x table's: the tap
/// reaches nothing under it), and the focus goes back to the table (the
/// table's menu anchor). An entry without a label shows its type's name
/// ([ContextMenuButtonItem.type]), as the 1.x table menu did.
///
/// The widgets-only table's own menu, as the 1.x table's
/// `MzTableContextMenu` was, so an app without Material has one.
/// Takes its entries as [ContextMenuButtonItem]s, as Flutter's
/// `contextMenuBuilder` menus do (`EditableText`, `SelectableRegion`),
/// grouped as [MzTableMaterialContextMenu.popup]'s are; that is the
/// Material popup form, in `package:mz_table/material.dart`.
class MzTableContextMenu extends StatelessWidget {
  /// The menu of [details], with [sections] after Copy and the row's
  /// actions.
  const MzTableContextMenu({
    required this.details,
    this.sections = const [],
    super.key,
  });

  /// Where and for what row the menu opened
  /// ([MzSliverTable.contextMenuBuilder]).
  final MzTableContextMenuDetails details;

  /// The app's entries, in groups after Copy and the row's actions; an
  /// empty group is left out.
  final List<List<ContextMenuButtonItem>> sections;

  @override
  Widget build(BuildContext context) {
    final copy = details.copy;
    MzPlainMenuEntry entry(String label, VoidCallback? onPressed) => (
      label: label,
      onPressed: onPressed == null
          ? null
          : () {
              details.hide();
              onPressed();
            },
    );
    final shown = [
      [if (copy != null) entry(MzTableLocalizations.of(context).copy, copy)],
      [
        for (final action in details.rowActions)
          entry(action.label, () => action.onPressed(details.index)),
      ],
      for (final section in sections)
        [
          for (final item in section)
            entry(item.label ?? item.type.name, item.onPressed),
        ],
    ];
    // No entries: no panel.
    if (shown.every((s) => s.isEmpty)) return const SizedBox.shrink();
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    return Stack(
      children: [
        // The 1.x table's barrier: a tap outside the menu closes it and reaches
        // nothing under it. The table's anchor has no barrier of its own
        // (a builder's own menu lets a press go on to the row under it).
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: details.hide,
            onSecondaryTap: details.hide,
          ),
        ),
        mzPlaceMenu(
          overlay.globalToLocal(details.anchor),
          MzPlainMenuPanel(sections: shown),
        ),
      ],
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('details', details))
      ..add(IterableProperty('sections', sections, defaultValue: const []));
  }
}

/// The table's one menu anchor, mixed into the keys' State as
/// `EditableTextState` mixes in its role parts: a row's context menu
/// (`MzTable.contextMenuBuilder`, with a popup menu route's open and close
/// animation) and the column menus, one at a time, over the keys' box.
@internal
mixin MzTableMenuAnchor on State<MzTableKeys>, TickerProvider {
  final MenuController _menu = MenuController();

  /// The context menu's open and close animation, allocated lazily on the
  /// first context-menu open so tables without open menus allocate no ticker.
  AnimationController? _menuMotion;
  CurvedAnimation? _menuAnimation;
  late final Animation<double> _menuFade = _menuAnimation!.drive(
    const _MzClampedCurveTween(_menuFadeCurve),
  );

  void _ensureMenuMotion() {
    if (_menuMotion != null) return;
    final motion = _menuMotion = AnimationController(vsync: this, value: 1)
      ..addStatusListener(_menuMotionChanged);
    _menuAnimation = CurvedAnimation(
      parent: motion,
      curve: Curves.linear,
      reverseCurve: _menuCloseCurve,
    );
  }

  /// Hides the menu's overlay once its close animation has run; set while
  /// it closes.
  VoidCallback? _hideMenu;

  /// What the open menu points at (A7), its details made again on every
  /// build of the overlay ([_menuNow]): a row's context menu at its row
  /// (and cell), a column's menu or the chooser it opened at the column's
  /// header cell; `where` the pointer opened it (global): null when a key
  /// opened a row's menu, which shows at the focused cell, or for the
  /// chooser.
  ({MzScreenPointer at, Offset? where})? _menuAt;

  Object? get _menuNow => switch (_menuAt) {
    (:final at, where: _) when !at.isHeader =>
      widget.contextMenuBuilder == null ? null : widget.rowOf(at),
    (:final at, where: null) =>
      widget.columnDialog != null && widget.plan.columnById(at.column!) != null
          ? (column: at.column!)
          : null,
    (:final at, :final where?) => widget.view.columnMenuOf(at.column!, where),
    null => null,
  };

  /// The cursor's (row, column index), clamped where it is read, or null.
  @protected
  (int, int)? cursorAt();

  /// Copies [ranges] (the context menu's copy).
  @protected
  Future<bool> copyCells({bool headers = false, List<MzCellRange>? ranges});

  /// What the context menu's copy takes, opened on [row] (cell [column]).
  @protected
  List<MzCellRange> menuRanges(int row, Object? column);

  @override
  void didUpdateWidget(MzTableKeys oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_menu.isOpen && _menuNow == null) _menu.close();
  }

  @override
  void dispose() {
    if (kIsWeb) mzTableMenuPresence(widget.view, open: false);
    _menuAnimation?.dispose();
    _menuMotion?.dispose();
    super.dispose();
  }

  /// [box] as the anchor of the table's one menu, when it has one (a
  /// context menu or column menus).
  @protected
  Widget menuAnchor(Widget box) {
    if (widget.contextMenuBuilder == null && !widget.columnMenu) return box;
    return ExcludeSemantics(
      excluding: !_menu.isOpen,
      child: RawMenuAnchor(
        controller: _menu,
        overlayBuilder: _menuOverlay,
        childFocusNode: widget.focusNode,
        onClose: _menuClosed,
        onOpenRequested: _menuOpenRequested,
        onCloseRequested: _menuCloseRequested,
        child: box,
      ),
    );
  }

  /// The box the menus anchor to (the keys' box over the table's visible
  /// part), whose rect places them.
  @protected
  final GlobalKey menuAnchorKey = GlobalKey(debugLabel: 'mz-table menu anchor');

  RenderBox? get _anchorBox =>
      switch (menuAnchorKey.currentContext?.findRenderObject()) {
        final RenderBox box when box.hasSize => box,
        _ => null,
      };

  bool _openingMenu = false;

  void _openMenu(MzScreenPointer at, [Offset? where, Offset? position]) {
    setState(() => _menuAt = (at: at, where: where));
    _openingMenu = true;
    try {
      _menu.open(position: position);
    } finally {
      _openingMenu = false;
    }
  }

  /// Opens the context menu of row [row] (cell [column]) at the global
  /// [position], or with none at the focused part of the row as the overlay
  /// lays out.
  void openContextMenu(Offset? position, int row, {Object? column}) {
    if (widget.contextMenuBuilder == null || _anchorBox == null) return;
    if (row < 0 || row >= widget.delegate.rowCount) return;
    final at = MzScreenPointer.at(widget.delegate, row, column: column);
    _openMenu(at, position);
  }

  /// Opens column [id]'s menu at the global [position] in the table's one
  /// menu anchor.
  void openColumnMenu(Object id, Offset position) {
    final box = _anchorBox;
    if (box == null || widget.view.columnMenuOf(id, position) == null) return;
    final local = box.globalToLocal(position);
    _openMenu(MzScreenPointer.header(id), position, local);
  }

  /// Opens [dialog] in the table's one menu anchor, centred over a barrier.
  void openColumnDialog(MzColumnDialog dialog) {
    if (widget.columnDialog == null) return;
    _openMenu(MzScreenPointer.header(dialog.column));
  }

  /// Closes the open menu.
  void closeMenu() => _menu.close();

  /// Whether a menu is open.
  bool get menuOpen => _menu.isOpen;

  /// Whether an open menu holds the keyboard focus.
  bool get menuHoldsFocus => _menu.isOpen && !widget.focusNode.hasPrimaryFocus;

  void _menuOpenRequested(Offset? position, VoidCallback showOverlay) {
    showOverlay();
    if (kIsWeb) mzTableMenuPresence(widget.view, open: true);
    if (_hideMenu != null) setState(() => _hideMenu = null);
    if (_menuAt?.at.isHeader ?? true) {
      _menuMotion?.value = 1;
      return;
    }
    _ensureMenuMotion();
    final style = widget.contextMenuAnimationStyle;
    final off =
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
        style?.duration == Duration.zero;
    final dur = style?.duration ?? _menuDuration;
    _menuAnimation!
      ..curve = style?.curve ?? Curves.linear
      ..reverseCurve = style?.reverseCurve ?? _menuCloseCurve;
    _menuMotion!
      ..duration = off ? Duration.zero : dur
      ..reverseDuration = off ? Duration.zero : style?.reverseDuration ?? dur
      ..forward(from: 0);
  }

  void _menuCloseRequested(VoidCallback hideOverlay) {
    final motion = _menuMotion;
    final instant =
        (_menuAt?.at.isHeader ?? true) ||
        motion == null ||
        motion.isDismissed ||
        motion.reverseDuration == Duration.zero;
    if (instant) return hideOverlay();
    setState(() => _hideMenu = hideOverlay);
    motion.reverse();
  }

  void _menuMotionChanged(AnimationStatus status) {
    final hide = _hideMenu;
    if (!status.isDismissed || hide == null) return;
    setState(() => _hideMenu = null);
    hide();
  }

  void _menuClosed() {
    if (!_menu.isOpen && !_openingMenu) {
      _menuAt = null;
      if (kIsWeb) mzTableMenuPresence(widget.view, open: false);
    }
    if (mounted) setState(() {});
  }

  ValueChanged<MzRowTapDetails>? get _keyTap =>
      MzTableScope.eventOf(context).table?.gestures?.onRowSecondaryTap;

  /// Whether the menu key (Shift+F10) acts: a context menu or a row
  /// secondary tap, and a cursor.
  @protected
  bool get menuKeyActs =>
      (widget.contextMenuBuilder != null || _keyTap != null) &&
      cursorAt() != null;

  (Rect, Rect)? _focusedRect(RenderBox box, int row, Object column) {
    final cell = widget.view.cellRect(row, column);
    if (cell == null) return null;
    final table = box.localToGlobal(Offset.zero) & box.size;
    final band = Rect.fromLTRB(table.left, cell.top, table.right, cell.bottom);
    final rowFocus = widget.navigation?.focusMode == MzCellFocusMode.row;
    return (rowFocus ? band : cell, band);
  }

  /// The menu key (Shift+F10) on the cursor.
  @protected
  void openMenuAtCursor() {
    final (at, box) = (cursorAt(), _anchorBox);
    if (at == null || box == null) return;
    final (row, id) = (at.$1, widget.leaves[at.$2].id);
    final shown = _focusedRect(box, row, id);
    if (_keyTap case final onTap?) {
      final rtl = Directionality.of(context) == TextDirection.rtl;
      final start = switch (shown) {
        (final r, _) => Offset(rtl ? r.right - 8 : r.left + 8, r.center.dy),
        null => box.localToGlobal(rtl ? box.size.topRight(Offset.zero) : .zero),
      };
      onTap(
        MzRowTapDetails(
          index: row,
          rowKey: widget.delegate.rowKey(row),
          column: id,
          globalPosition: start,
          localPosition: shown == null ? .zero : start - shown.$2.topLeft,
        ),
      );
      if (!mounted || row >= widget.delegate.rowCount) return;
    }
    if (shown == null) unawaited(widget.view.revealCell(row, id));
    openContextMenu(null, row, column: id);
  }

  /// Opens the column menu of [column] as the context menu key on its header
  /// cell does.
  void openColumnMenuByKey(Object column, [Offset? fallback]) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final box = _anchorBox;
    widget.onColumnMenuKey?.call(
      column,
      fallback ??
          box?.localToGlobal(
            rtl ? box.size.topRight(Offset.zero) : Offset.zero,
          ) ??
          Offset.zero,
    );
  }

  Widget _menuOverlay(BuildContext context, RawMenuOverlayInfo info) {
    final Widget menu;
    switch ((_menuAt?.at, _menuNow)) {
      case (final p?, final int now) when widget.contextMenuBuilder != null:
        final box = _anchorBox;
        if (box == null) return const SizedBox.shrink();
        _ensureMenuMotion();
        final (id, key) = (p.column, p.rowKey);
        final swiping = widget.swiping;
        final anchor =
            _menuAt?.where ??
            (id != null ? _focusedRect(box, now, id)?.$1.center : null) ??
            box.localToGlobal(box.size.center(Offset.zero));
        final details = MzTableContextMenuDetails(
          anchor: anchor,
          index: now,
          rowKey: key,
          cell: id == null
              ? null
              : MzTableVicinity(row: now, column: id, rowKey: key),
          hide: _menu.close,
          animation: _menuAnimation!,
          copy: widget.clipboard == null
              ? null
              : () => unawaited(copyCells(ranges: menuRanges(now, id))),
          rowActions: swiping != null && (swiping.canSwipe?.call(now) ?? true)
              ? swiping.actions
              : const [],
        );
        final hiding = _hideMenu != null;
        menu = IgnorePointer(
          ignoring: hiding,
          child: ExcludeFocus(
            excluding: hiding,
            child: FadeTransition(
              opacity: _menuFade,
              child: widget.contextMenuBuilder!(context, details),
            ),
          ),
        );
      case (_, final MzColumnMenuDetails details):
        menu = mzPlaceMenu(
          info.anchorRect.topLeft + (info.position ?? Offset.zero),
          MzTableSlots.maybeOf(context)?.columnMenuBuilder
                  ?.call(context, details) ??
              MzPlainColumnMenu(details: details),
        );
      case (_, final MzColumnDialog dialog) when widget.columnDialog != null:
        menu = FocusScope(
          child: Center(child: widget.columnDialog!(context, dialog)),
        );
      default:
        return const SizedBox.shrink();
    }
    final dialog = (_menuAt?.at.isHeader ?? false) && _menuAt?.where == null;
    final close = _menu.close;
    return Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            label: MzTableLocalizations.of(context).dismissMenu,
            button: true,
            onTap: close,
            child: dialog
                ? GestureDetector(
                    behavior: .opaque,
                    excludeFromSemantics: true,
                    onTap: close,
                    onSecondaryTap: close,
                    child: const ColoredBox(color: Color(0x8A000000)),
                  )
                : null,
          ),
        ),
        TapRegion(
          onTapOutside: dialog ? null : (_) => close(),
          child: FocusTraversalGroup(child: menu),
        ),
      ],
    );
  }
}

const Duration _menuDuration = Duration(milliseconds: 300);
const Curve _menuCloseCurve = Interval(0, 2 / 3);
const Curve _menuFadeCurve = Interval(0, 1 / 3);

class _MzClampedCurveTween extends Animatable<double> {
  const _MzClampedCurveTween(this.curve);

  final Curve curve;

  @override
  double transform(double t) => curve.transform(t.clamp(0.0, 1.0));
}
