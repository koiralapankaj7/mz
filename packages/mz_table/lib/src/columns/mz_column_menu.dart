/// @docImport 'package:mz_table/material.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_hiding.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_resizing.dart';
/// @docImport 'package:mz_table/src/context_menu/mz_table_context_menu.dart';
/// @docImport 'package:mz_table/src/filtering/mz_table_filtering.dart';
/// @docImport 'package:mz_table/src/grouping/mz_table_grouping.dart';
/// @docImport 'package:mz_table/src/sorting/mz_table_sorting.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_slots.dart';
library;

import 'dart:async' show FutureOr;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/filtering/mz_value_checklist.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/table/mz_table_controller.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

/// Configuration for the per-column header menu on an [MzTable] or
/// [MzSliverTable].
///
/// Opens from a header cell's menu button or secondary tap (right click) and
/// reports user choices through the feature configurations that own them. An
/// entry appears only when its backing feature callback is configured (for
/// example [MzTableSorting.onSort] for sort entries or
/// [MzTablePinning.onPinChanged] for pin entries), and a column whose
/// [MzColumn.actions] excludes [MzColumnAction.menu] shows no menu.
///
/// When [filterDialog] is `true`, a "Filter…" entry opens a dialog with the
/// column's filter box (or an [MzValueChecklist] when [checklist] is non-null)
/// via [MzTableSlots.showFilterBox] or [MzTableSlots.showFilterDialog],
/// reporting through [MzTableFiltering.onChanged]. When [columnChooser] is
/// `true`, a "Columns…" entry opens a column visibility checklist built by
/// [MzTableSlots.columnChooserBuilder], reporting through
/// [MzColumnHiding.onChanged]. Neither entry appears without its slot.
///
/// The menu renders inside the table's shared [RawMenuAnchor] overlay (at most
/// one menu open at a time) using [MzTableSlots.columnMenuBuilder] when in
/// scope (such as under [MzMaterialTableTheme]), or a plain widgets-layer menu
/// panel otherwise.
///
/// ```dart
/// MzTable(
///   delegate: delegate,
///   columns: columns,
///   sorting: MzTableSorting(sortKeys: sortKeys, onSort: handleSort),
///   columnMenu: const MzColumnMenu(
///     filterDialog: true,
///     columnChooser: true,
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzSliverTable.columnMenu], where this configuration is supplied.
///  * [MzColumnMenuBuilder], which customizes the generated menu sections.
///  * [MzTableSlots.columnMenuBuilder], which customizes menu presentation.
@immutable
class MzColumnMenu with Diagnosticable {
  /// Creates an [MzColumnMenu] configuration.
  const MzColumnMenu({
    this.builder,
    this.filterDialog = false,
    this.checklist,
    this.columnChooser = false,
  });

  /// Callback that customizes the menu sections before the menu opens.
  ///
  /// Receives an [MzColumnMenuRequest] and the default menu sections, and
  /// returns the sections to display (adding [MzColumnMenuItem.custom] entries,
  /// removing, or reordering entries). Returning an empty list prevents the
  /// menu from opening. Only whether this callback is non-null participates in
  /// [operator ==].
  final MzColumnMenuBuilder? builder;

  /// Whether a "Filter…" entry is offered to open a filter dialog.
  ///
  /// Requires [MzTableFiltering.onChanged], a filterable column, and the
  /// corresponding filter dialog slot in [MzTableSlots]. A "Clear filter"
  /// entry still appears while the column is filtered regardless of this flag.
  /// Defaults to `false`.
  final bool filterDialog;

  /// Optional Excel-style value checklist configuration for the "Filter…"
  /// dialog.
  ///
  /// Displays distinct column values with row counts from
  /// [MzTableFiltering.countsFor], a search field, "(Select all)", and
  /// "(Blanks)". When `null`, the dialog shows the column's standard filter
  /// box instead.
  final MzValueChecklist? checklist;

  /// Whether a "Columns…" entry is offered to open the column chooser.
  ///
  /// Requires [MzColumnHiding.onChanged] and
  /// [MzTableSlots.columnChooserBuilder]. Defaults to `false`.
  final bool columnChooser;

  Object get _fields =>
      (builder == null, filterDialog, checklist, columnChooser);

  @override
  bool operator ==(Object other) =>
      other is MzColumnMenu && other._fields == _fields;

  @override
  int get hashCode => _fields.hashCode;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    final a = properties.add;
    a(ObjectFlagProperty<Function>.has('builder', builder));
    a(
      FlagProperty(
        'filterDialog',
        value: filterDialog,
        ifTrue: 'filter dialog',
      ),
    );
    a(DiagnosticsProperty('checklist', checklist, defaultValue: null));
    a(
      FlagProperty(
        'columnChooser',
        value: columnChooser,
        ifTrue: 'column chooser',
      ),
    );
  }
}

/// Context describing the column and position for which an [MzColumnMenu] is
/// opening.
///
/// Passed to [MzColumnMenuBuilder].
@immutable
class MzColumnMenuRequest {
  /// Creates an [MzColumnMenuRequest] for [column] at global [position].
  const MzColumnMenuRequest({
    required this.column,
    required this.position,
    required this.controller,
  });

  /// The column for which the menu is opening.
  final MzColumn column;

  /// The anchor point where the menu was requested, in global coordinates.
  final Offset position;

  /// The table's [MzTableController] for inspecting or updating cursor, range,
  /// or edit draft state from custom menu actions.
  final MzTableController controller;
}

/// Signature for a callback that customizes the sections of an [MzColumnMenu].
///
/// Receives [request] and the table's generated [defaults] (grouped into
/// sections separated by dividers). Returning [defaults] keeps the built-in
/// entries unchanged; entries can be added with [MzColumnMenuItem.custom],
/// removed, or reordered by [MzColumnMenuItem.action]. Returning an empty list
/// suppresses the menu.
typedef MzColumnMenuBuilder = List<List<MzColumnMenuItem>> Function(
  MzColumnMenuRequest request,
  List<List<MzColumnMenuItem>> defaults,
);

/// Signature for a slot builder ([MzTableSlots.columnMenuBuilder]) that builds
/// the menu panel widget for an open column menu from [details].
///
/// The table positions the returned widget near [MzColumnMenuDetails.position]
/// and expects entries to dispatch via [MzColumnMenuDetails.choose].
typedef MzColumnMenuWidgetBuilder = Widget Function(
  BuildContext context,
  MzColumnMenuDetails details,
);

/// Built-in and custom actions available in an [MzColumnMenu].
enum MzColumnMenuAction {
  /// Action that sorts the column in ascending order.
  sortAscending,

  /// Action that sorts the column in descending order.
  sortDescending,

  /// Action that removes the column's active sort.
  clearSort,

  /// Action that opens the column's filter dialog
  /// ([MzColumnMenu.filterDialog]), reporting through
  /// [MzTableFiltering.onChanged].
  filter,

  /// Action that clears the column's active filter by reporting an empty
  /// [MzColumnFilterInput] through [MzTableFiltering.onChanged].
  clearFilter,

  /// Action that appends the column to the table's row grouping through
  /// [MzTableGrouping.onGroupingChanged].
  group,

  /// Action that removes the column from the table's row grouping through
  /// [MzTableGrouping.onGroupingChanged].
  ungroup,

  /// Action that pins the column to the leading edge.
  pinLeading,

  /// Action that pins the column to the trailing edge.
  pinTrailing,

  /// Action that unpins the column.
  unpin,

  /// Action that pins every shown column up to and including this column to
  /// the leading edge through [MzTablePinning.onPinChanged].
  pinUpToHere,

  /// Action that unpins all leading-pinned data columns through
  /// [MzTablePinning.onPinChanged].
  unpinLeading,

  /// Action that auto-fits this column's width to its content, reported as a
  /// single [MzColumnResizeEnd] with [MzColumnResizeReason.fit].
  autoFit,

  /// Action that auto-fits all shown resizable columns to their content,
  /// reported as a single [MzColumnResizeEnd] with [MzColumnResizeReason.fit].
  autoFitAll,

  /// Action that distributes the table's available width proportionally among
  /// shown resizable columns within their bounds, reported as a single
  /// [MzColumnResizeEnd] with [MzColumnResizeReason.fit].
  sizeToFit,

  /// Action that hides the column by reporting an [MzColumnVisibilityChange]
  /// through [MzColumnHiding.onChanged].
  hide,

  /// Action that minimizes the column to a strip or restores it by reporting
  /// an [MzColumnMinimizeChange] through [MzColumnHiding.onChanged].
  minimize,

  /// Action that opens the column chooser ([MzColumnMenu.columnChooser]),
  /// reporting through [MzColumnHiding.onChanged].
  chooser,

  /// Application-defined action created with [MzColumnMenuItem.custom], which
  /// calls [MzColumnMenuItem.onSelected] when chosen.
  custom,
}

/// An entry in an [MzColumnMenu], representing either a built-in [action] or an
/// application-defined [MzColumnMenuItem.custom] entry.
@immutable
class MzColumnMenuItem {
  /// Creates a built-in [MzColumnMenuItem] for [action] displaying [label].
  ///
  /// The [action] argument must not be [MzColumnMenuAction.custom]; custom
  /// entries are created with [MzColumnMenuItem.custom].
  const MzColumnMenuItem(this.action, this.label, {this.enabled = true})
    : assert(
        action != .custom,
        'MzColumnMenuItem: use MzColumnMenuItem.custom for a custom entry',
      ),
      onSelected = null;

  /// Creates a custom [MzColumnMenuItem] displaying [label] that calls
  /// [onSelected] when chosen.
  const MzColumnMenuItem.custom(
    this.label, {
    required FutureOr<void> Function() this.onSelected,
    this.enabled = true,
  }) : action = .custom;

  /// The action performed when this entry is selected.
  final MzColumnMenuAction action;

  /// The localized text displayed for this entry.
  ///
  /// Built-in entries obtain their labels from [MzTableLocalizations].
  final String label;

  /// Callback called when a [MzColumnMenuAction.custom] entry is selected.
  ///
  /// Always `null` for built-in entries.
  final FutureOr<void> Function()? onSelected;

  /// Whether this entry can be selected.
  ///
  /// Defaults to `true`. Disabled entries are rendered dimmed and ignored by
  /// [MzColumnMenuDetails.choose].
  final bool enabled;

  Object get _fields => (action, label, onSelected, enabled);

  @override
  bool operator ==(Object other) =>
      other is MzColumnMenuItem && other._fields == _fields;

  @override
  int get hashCode => _fields.hashCode;

  @override
  String toString() => 'MzColumnMenuItem(${action.name}, $label)';
}

/// Snapshot of an open column menu passed to [MzColumnMenuWidgetBuilder].
///
/// Mirrors [MzTableContextMenuDetails] for row context menus by providing the
/// target [column], anchor [position], non-empty item [sections], and callbacks
/// to select an entry or dismiss the menu.
@immutable
class MzColumnMenuDetails {
  /// Creates an [MzColumnMenuDetails] for [column] at [position] with
  /// [sections].
  const MzColumnMenuDetails({
    required this.column,
    required this.position,
    required this.sections,
    required this.onChosen,
    required this.hide,
  });

  /// The column for which the menu is open.
  final MzColumn column;

  /// The position where the menu was opened, in global coordinates.
  final Offset position;

  /// The menu entries grouped into non-empty sections separated by dividers.
  final List<List<MzColumnMenuItem>> sections;

  /// Callback that executes a selected entry.
  ///
  /// Dispatches to the table's built-in handler for built-in actions or calls
  /// [MzColumnMenuItem.onSelected] for custom entries.
  final ValueChanged<MzColumnMenuItem> onChosen;

  /// Callback that dismisses the open menu.
  final VoidCallback hide;

  /// Dismisses the menu and executes [item] if [MzColumnMenuItem.enabled] is
  /// `true`.
  void choose(MzColumnMenuItem item) {
    if (!item.enabled) return;
    hide();
    onChosen(item);
  }

  @override
  String toString() => 'MzColumnMenuDetails(${column.id}, $position)';
}

/// Builds the default menu sections for [column] using localized [strings] and
/// the active feature flags.
@internal
List<List<MzColumnMenuItem>> mzColumnMenuDefaults(
  MzTableLocalizations strings,
  MzColumn column, {
  required bool sorting,
  required bool sorted,
  required bool pins,
  required MzColumnPin shown,
  required bool hasLeadingPins,
  bool? grouped,
  bool filtered = false,
  bool fits = false,
  bool hides = false,
  bool minimized = false,
  bool filters = false,
  bool chooser = false,
}) {
  MzColumnMenuItem item(MzColumnMenuAction action, String label) =>
      MzColumnMenuItem(action, label);
  final trailing = shown == .trailing;
  final name = column.labelOr(strings.untitledColumn);
  final pinnable = pins && column.can(.pin);
  return [
    if (sorting)
      [
        item(.sortAscending, strings.sortAscending),
        item(.sortDescending, strings.sortDescending),
        if (sorted) item(.clearSort, strings.clearSort),
      ],
    [
      if (filters) item(.filter, strings.filterMenuItem),
      if (filtered) item(.clearFilter, strings.clearFilter),
      if (grouped case true)
        item(.ungroup, strings.ungroup(name))
      else if (grouped case false)
        item(.group, strings.groupBy(name)),
    ],
    [
      if (pinnable) ...[
        if (shown != .leading) item(.pinLeading, strings.pinLeading),
        if (!trailing) item(.pinTrailing, strings.pinTrailing),
        if (shown != .none) item(.unpin, strings.unpin),
        if (!trailing) item(.pinUpToHere, strings.pinUpToHere),
      ],
      if (pins && hasLeadingPins) item(.unpinLeading, strings.unpinLeading),
      if (fits) ...[
        item(.autoFit, strings.autoFitWidth),
        item(.autoFitAll, strings.autoFitAllColumns),
        item(.sizeToFit, strings.sizeColumnsToFit),
      ],
      if (hides && column.can(.minimize))
        item(
          .minimize,
          minimized ? strings.restoreColumn : strings.minimizeColumn,
        ),
      if (hides && column.can(.hide)) item(.hide, strings.hideColumn),
    ],
    if (chooser) [item(.chooser, strings.chooseColumnsMenuItem)],
  ];
}

/// Returns an [MzColumnPinChange] that assigns [pin] to column [id] in [shown],
/// or an empty change when the column already has that pin.
@internal
MzColumnPinChange mzPinChange(
  List<(MzColumn, MzColumnPin)> shown,
  Object id,
  MzColumnPin pin,
) => MzColumnPinChange({
  for (final (c, at) in shown)
    if (c.id == id && at != pin && c.pin != pin) id: pin,
});

/// Returns an [MzColumnPinChange] that unpins all leading-pinned columns in
/// [shown] whose [MzColumn.actions] permit [MzColumnAction.pin].
@internal
MzColumnPinChange mzUnpinLeadingChange(List<(MzColumn, MzColumnPin)> shown) =>
    MzColumnPinChange({
      for (final (c, at) in shown)
        if (at == .leading && c.can(.pin)) c.id: .none,
    });

/// Returns an [MzColumnPinChange] that pins all columns in [shown] up to and
/// including [id] to the leading edge and unpins later leading columns.
///
/// Reorders [order] when needed to preserve the visible order of newly pinned
/// columns. Trailing pins are left unchanged. Returns `null` when [id] is not
/// in [shown] or is currently trailing-pinned.
@internal
MzColumnPinChange? mzPinUpToChange(
  List<(MzColumn, MzColumnPin)> shown,
  List<Object> order,
  Object id,
) {
  final at = shown.indexWhere((e) => e.$1.id == id);
  if (at < 0 || shown[at].$2 == .trailing) return null;
  final toPin = [
    for (final (c, pin) in shown.take(at + 1))
      if (pin != .trailing && (pin == .leading || c.can(.pin))) c.id,
  ];
  final pinned = toPin.toSet();
  final inOrder = [
    for (final c in order)
      if (pinned.contains(c)) c,
  ];
  final pins = <Object, MzColumnPin>{
    for (final (c, _) in shown.take(at + 1))
      if (pinned.contains(c.id) && c.pin != .leading && c.can(.pin))
        c.id: .leading,
    for (final (c, pin) in shown.skip(at + 1))
      if (pin == .leading && c.can(.pin)) c.id: .none,
  };
  final moves = !listEquals(inOrder, toPin);
  if (pins.isEmpty && !moves) return const MzColumnPinChange({});
  return MzColumnPinChange(
    Map.unmodifiable(pins),
    order: moves
        ? List.unmodifiable([
            ...toPin,
            for (final c in order)
              if (!pinned.contains(c)) c,
          ])
        : null,
  );
}

/// Record identifying the column that opened an anchored column chooser
/// ([MzColumnMenuAction.chooser]).
@internal
typedef MzColumnDialog = ({Object column});

/// Signature for a builder that constructs an open [MzColumnDialog] from the
/// table's current state.
@internal
typedef MzColumnDialogBuilder = Widget Function(
  BuildContext context,
  MzColumnDialog dialog,
);

/// Positions [panel] at overlay-local [anchor], clamping it within the overlay
/// bounds.
@internal
Widget mzPlaceMenu(Offset anchor, Widget panel) => Builder(
  builder: (context) => CustomSingleChildLayout(
    delegate: _MzMenuLayoutDelegate(
      anchor: anchor,
      rtl: Directionality.maybeOf(context) == .rtl,
    ),
    child: panel,
  ),
);

final class _MzMenuLayoutDelegate extends SingleChildLayoutDelegate {
  _MzMenuLayoutDelegate({required this.anchor, required this.rtl});

  final Offset anchor;
  final bool rtl;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final x = (rtl ? anchor.dx - childSize.width : anchor.dx).clamp(
      0.0,
      math.max(0.0, size.width - childSize.width),
    );
    final y =
        (anchor.dy + childSize.height <= size.height
                ? anchor.dy
                : anchor.dy - childSize.height)
            .clamp(0.0, math.max(0.0, size.height - childSize.height));
    return Offset(x.toDouble(), y.toDouble());
  }

  @override
  bool shouldRelayout(_MzMenuLayoutDelegate oldDelegate) =>
      oldDelegate.anchor != anchor || oldDelegate.rtl != rtl;
}

/// Fallback widgets-layer column menu panel rendered when no
/// [MzTableSlots.columnMenuBuilder] is in scope.
@internal
class MzPlainColumnMenu extends StatelessWidget {
  /// Creates an [MzPlainColumnMenu] displaying [details].
  const MzPlainColumnMenu({required this.details, super.key});

  /// The open column menu details.
  final MzColumnMenuDetails details;

  @override
  Widget build(BuildContext context) => MzPlainMenuPanel(
    sections: [
      for (final section in details.sections)
        [
          for (final item in section)
            (
              label: item.label,
              onPressed: item.enabled ? () => details.choose(item) : null,
            ),
        ],
    ],
  );
}

/// Record representing a single entry in an [MzPlainMenuPanel].
@internal
typedef MzPlainMenuEntry = ({String label, VoidCallback? onPressed});

/// Fallback widgets-layer menu panel shared by the column menu and
/// [MzTableContextMenu].
///
/// Renders non-empty [sections] separated by hairlines in the table's token
/// colors, autofocuses the first enabled entry, and supports arrow navigation,
/// Enter/Space activation, and scrolling when taller than the viewport.
@internal
class MzPlainMenuPanel extends StatelessWidget {
  /// Creates an [MzPlainMenuPanel] displaying [sections].
  const MzPlainMenuPanel({required this.sections, super.key});

  /// The grouped menu entries to display.
  final List<List<MzPlainMenuEntry>> sections;

  @override
  Widget build(BuildContext context) {
    final tokens = MzTableTokens.of(context);
    final colors = tokens.colors;
    final shown = [
      for (final s in sections)
        if (s.isNotEmpty) s,
    ];
    final first = [for (final s in shown) ...s]
        .indexWhere((item) => item.onPressed != null);
    var at = 0;
    return Shortcuts(
      shortcuts: _menuKeys,
      child: FocusScope(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface,
            border: .all(color: colors.outline),
            borderRadius: .circular(tokens.radii.small),
          ),
          // A menu taller than the screen (a large text scale) scrolls, as
          // `MenuAnchor`'s panel does.
          child: IntrinsicWidth(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: .min,
                crossAxisAlignment: .stretch,
                children: [
                  for (final (index, section) in shown.indexed) ...[
                    if (index > 0)
                      SizedBox(
                        height: 1,
                        child: ColoredBox(color: colors.outline),
                      ),
                    for (final item in section)
                      MzPlainButton(
                        autofocus: at++ == first,
                        onPressed: item.onPressed,
                        child: Text(item.label),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const Map<ShortcutActivator, Intent> _menuKeys = {
  SingleActivator(LogicalKeyboardKey.arrowDown): NextFocusIntent(),
  SingleActivator(LogicalKeyboardKey.arrowUp): PreviousFocusIntent(),
  SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
};

/// Fallback widgets-layer button used inside plain table menus and dialogs.
///
/// Highlights on hover or focus in the table's token colors, activates via
/// tap, Enter, or Space, and exposes checkbox semantics when [checked] is
/// non-null.
@internal
class MzPlainButton extends StatefulWidget {
  /// Creates an [MzPlainButton] displaying [child] and calling [onPressed].
  const MzPlainButton({
    required this.child,
    required this.onPressed,
    super.key,
    this.autofocus = false,
    this.checked,
  });

  /// The widget displayed inside the button.
  final Widget child;

  /// Callback called when the button is activated, or `null` to disable it.
  final VoidCallback? onPressed;

  /// Whether this button requests focus automatically when mounted.
  ///
  /// Defaults to `false`.
  final bool autofocus;

  /// Optional checked state reported to assistive technologies.
  ///
  /// When `null`, this widget reports standard button semantics.
  final bool? checked;

  @override
  State<MzPlainButton> createState() => _MzPlainButtonState();
}

class _MzPlainButtonState extends State<MzPlainButton> {
  bool _focused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    final onPressed = widget.onPressed;
    final enabled = onPressed != null;
    final lit = (_focused || _hovered) && enabled;
    return Semantics(
      button: widget.checked == null,
      checked: widget.checked,
      enabled: enabled,
      child: FocusableActionDetector(
        enabled: enabled,
        autofocus: widget.autofocus,
        onShowFocusHighlight: (on) => setState(() => _focused = on),
        onShowHoverHighlight: (on) => setState(() => _hovered = on),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => onPressed?.call(),
          ),
        },
        child: GestureDetector(
          behavior: .opaque,
          onTap: onPressed,
          child: ColoredBox(
            color: lit
                ? colors.onSurface.withValues(alpha: 0.08)
                : const Color(0x00000000),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: DefaultTextStyle.merge(
                style: TextStyle(
                  color: enabled
                      ? colors.onSurface
                      : colors.onSurface.withValues(alpha: 0.38),
                ),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
