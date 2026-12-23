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
import 'package:mz_table/src/table/mz_table_semantics.dart';
import 'package:mz_table/src/theme/mz_table_slots.dart';

/// Signature for [MzTable.contextMenuBuilder] and
/// [MzSliverTable.contextMenuBuilder] returning a context menu widget for
/// [details].
///
/// The returned widget is displayed in the overlay of the table's shared
/// [RawMenuAnchor].
typedef MzTableContextMenuBuilder = Widget Function(
  BuildContext context,
  MzTableContextMenuDetails details,
);

/// Contextual details passed to [MzTableContextMenuBuilder] when a row or cell
/// context menu is opened.
///
/// Menus open on secondary tap, long press, or the context menu keyboard
/// shortcut (Shift+F10 / Menu key) at the focused cell. Built-in actions
/// ([copy] and [rowActions]) are provided alongside the global [anchor] point
/// and a [hide] callback.
///
/// See also:
///
///  * [MzTableContextMenu], the default widgets-layer context menu widget.
///  * [MzTableMaterialContextMenu], the Material popup context menu in
///    `package:mz_table/material.dart`.
@immutable
class MzTableContextMenuDetails {
  /// Creates an [MzTableContextMenuDetails] for row [index] anchored at
  /// [anchor].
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

  /// The global screen position where the menu should be anchored.
  ///
  /// Matches the pointer position for mouse/touch triggers or the center of
  /// the focused cell for keyboard triggers.
  final Offset anchor;

  /// The current delegate row index of the targeted row.
  ///
  /// Updated if rows move while the menu remains open; removing the row closes
  /// the menu. Actions executed after the menu opens can look up records by
  /// [rowKey] for stability across row reorders.
  final int index;

  /// The stable key of the targeted row, or `null` when the delegate does not
  /// provide row keys.
  final Object? rowKey;

  /// The specific cell on which the menu was opened, or `null` when opened on
  /// the row as a whole.
  final MzTableVicinity? cell;

  /// Callback that closes the open context menu.
  final VoidCallback hide;

  /// Callback that copies the selected cells (or the targeted row) to the
  /// clipboard, or `null` when [MzTableClipboard] is not configured.
  final VoidCallback? copy;

  /// Swipe actions configured on the targeted row via
  /// [MzSliverTable.rowSwiping], exposed here for pointer and keyboard access.
  final List<MzSwipeAction> rowActions;

  /// The open/close animation driving the menu transition from `0.0` to `1.0`
  /// as configured by [MzSliverTable.contextMenuAnimationStyle].
  ///
  /// Defaults to [kAlwaysCompleteAnimation].
  final Animation<double> animation;

  @override
  String toString() =>
      'MzTableContextMenuDetails($index, ${cell?.column}, $anchor)';
}

/// Default widgets-layer context menu for a table row or cell.
///
/// Renders Copy (when [MzTableContextMenuDetails.copy] is non-null, labeled
/// with [MzTableLocalizations.copy]), the row's swipe actions
/// ([MzTableContextMenuDetails.rowActions]), and any custom [sections]
/// separated by dividers inside a panel positioned at
/// [MzTableContextMenuDetails.anchor].
///
/// Supports keyboard navigation with arrow keys, Enter/Space activation,
/// and Escape or outside-tap dismissal over an opaque barrier. Entries whose
/// [ContextMenuButtonItem.label] is `null` display their
/// [ContextMenuButtonItem.type] name.
///
/// ```dart
/// MzTable.builder(
///   rowCount: 10,
///   rowKey: (row) => row,
///   columns: [
///     MzColumn(id: 'name', title: 'Name', text: (row) => 'Row $row'),
///   ],
///   clipboard: const MzTableClipboard(),
///   contextMenuBuilder: (context, details) => MzTableContextMenu(
///     details: details,
///     sections: [
///       [
///         ContextMenuButtonItem(
///           label: 'Inspect',
///           onPressed: () {
///             // Handle row details.rowKey.
///           },
///         ),
///       ],
///     ],
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzTableContextMenuDetails], the metadata passed to [details].
///  * [MzTableMaterialContextMenu], the Material popup alternative exported by
///    `package:mz_table/material.dart`.
class MzTableContextMenu extends StatelessWidget {
  /// Creates an [MzTableContextMenu] for [details] with optional extra
  /// [sections].
  const MzTableContextMenu({
    required this.details,
    this.sections = const [],
    super.key,
  });

  /// The context menu details provided by [MzTable.contextMenuBuilder] or
  /// [MzSliverTable.contextMenuBuilder].
  final MzTableContextMenuDetails details;

  /// Custom menu item groups appended after Copy and row swipe actions.
  ///
  /// Empty groups are omitted. Defaults to an empty list.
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

  // Lazily allocated on the first context-menu open so tables without open
  // menus allocate no ticker.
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

  // Hides the menu overlay once its close animation finishes.
  VoidCallback? _hideMenu;

  // Pointer to the active menu target (row context menu, column menu, or
  // column dialog) and optional global trigger position.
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
    if (widget.contextMenuBuilder == null && !widget.columnMenu) {
      if (_menu.isOpen) _menu.close();
      if (_menuAt != null || _menu.isOpen) _menuClosed();
    } else if (!widget.columnMenu && (_menuAt?.at.isHeader ?? false)) {
      if (_menu.isOpen) _menu.close();
      _menuClosed();
    } else if (_menu.isOpen && _menuNow == null) {
      _menu.close();
    }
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

  /// Opens [dialog] centered over a modal barrier in the table's menu anchor.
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

  MzRowGestureCallback? get _keyTap =>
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
      final result = onTap(
        MzRowTapDetails(
          index: row,
          rowKey: widget.delegate.rowKey(row),
          column: id,
          globalPosition: start,
          localPosition: shown == null ? .zero : start - shown.$2.topLeft,
        ),
      );
      if (!mounted ||
          result == MzGestureResult.handled ||
          row >= widget.delegate.rowCount) {
        return;
      }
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
    final tableSemantics = MzTableSemantics.maybeOf(this.context);
    final tableScopeId = MzTableSemantics.scopeIdOf(this.context);
    final hasSemantics = tableSemantics != null || tableScopeId != null;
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
        final builtMenu = Builder(
          builder: (menuContext) {
            final content = widget.contextMenuBuilder!(menuContext, details);
            if (hiding) return content;
            return mzWrapTableSemantics(
              menuContext,
              target: (scopeId) => MzTableContextMenuTarget(scopeId: scopeId),
              child: content,
            );
          },
        );
        menu = IgnorePointer(
          ignoring: hiding,
          child: ExcludeFocus(
            excluding: hiding,
            child: FadeTransition(opacity: _menuFade, child: builtMenu),
          ),
        );
      case (_, final MzColumnMenuDetails details):
        menu = mzPlaceMenu(
          info.anchorRect.topLeft + (info.position ?? Offset.zero),
          Builder(
            builder: (menuContext) => mzWrapTableSemantics(
              menuContext,
              target: (scopeId) => MzTableColumnMenuTarget(
                scopeId: scopeId,
                columnId: details.column.id,
              ),
              child:
                  MzTableSlots.maybeOf(menuContext)?.columnMenuBuilder
                      ?.call(menuContext, details) ??
                  MzPlainColumnMenu(details: details),
            ),
          ),
        );
      case (_, final MzColumnDialog dialog) when widget.columnDialog != null:
        menu = FocusScope(
          child: Center(
            child: Builder(
              builder: (dialogContext) =>
                  widget.columnDialog!(dialogContext, dialog),
            ),
          ),
        );
      default:
        return const SizedBox.shrink();
    }
    final dialog = (_menuAt?.at.isHeader ?? false) && _menuAt?.where == null;
    final close = _menu.close;
    final Widget content = Stack(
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
    return hasSemantics
        ? MzTableSemantics(
            resolver: tableSemantics ?? MzTableSemanticsResolver.disabled,
            scopeId: tableScopeId,
            child: content,
          )
        : content;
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
