/// @docImport 'package:mz_table/src/sorting/mz_table_sorting.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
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

/// The column menu of a table ([MzSliverTable.columnMenu]): a menu on each
/// header cell (a right click on it) whose entries report through the
/// features that own them.
///
/// The sort entries show with `sorting:` (reported through
/// [MzTableSorting.onSort]), the pin entries with a [MzTablePinning] that
/// has [MzTablePinning.onPinChanged]; an entry shows only where its
/// callback is set, and the table changes nothing itself. A column whose
/// [MzColumn.actions] lacks [MzColumnAction.menu] has no menu.
///
/// "Filter…" ([filterDialog]) opens a dialog on a route with the column's
/// filter box (or, with [checklist], its value checklist) that reports
/// through `MzTableFiltering.onChanged` (`MzTableSlots.showFilterBox`,
/// `.showFilterDialog`); "Columns…" ([columnChooser]) opens a checklist of
/// every column that reports through `MzColumnHiding.onChanged`, in the
/// table's menu anchor, built as the table builds, so it shows the app's
/// columns as the app gives them back (`MzTableSlots.columnChooserBuilder`).
/// Neither shows without its slot.
///
/// The menu opens in the overlay of the table's one `RawMenuAnchor`, the
/// one its context menu opens through (one menu at a time), and looks as
/// the [MzTableSlots.columnMenuBuilder] in scope builds it: Material's
/// under `MzMaterialTableTheme`, a plain list of entries without one.
///
/// ```dart
/// MzTable(
///   delegate: delegate,
///   columns: columns,
///   sorting: MzTableSorting(sortKeys: keys, onSort: sort),
///   columnMenu: const MzColumnMenu(),
/// )
/// ```
@immutable
class MzColumnMenu with Diagnosticable {
  /// A column menu.
  const MzColumnMenu({
    this.builder,
    this.filterDialog = false,
    this.checklist,
    this.columnChooser = false,
  });

  /// Edits the menu's entries: given the request and the default sections,
  /// returns the sections to show (add [MzColumnMenuItem.custom] entries,
  /// remove or reorder them); an empty list opens no menu.
  final MzColumnMenuBuilder? builder;

  /// Whether "Filter…" opens a dialog with the column's filter box (with
  /// a `filtering:` that reports, `MzTableFiltering.onChanged`, and a
  /// column that has a box); "Clear filter" shows while the column is
  /// filtered either way.
  final bool filterDialog;

  /// The Excel-style value checklist of the "Filter…" dialog: the column's
  /// values with the number of rows of each (from
  /// `MzTableFiltering.countsFor`, read as it opens), a search box,
  /// "(Select all)" and "(Blanks)"; the column's own box when null.
  final MzValueChecklist? checklist;

  /// Whether "Columns…" opens a checklist that shows and hides columns
  /// (with a `columnHiding:` that reports, `MzColumnHiding.onChanged`).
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

/// What a column menu was opened on; see [MzColumnMenuBuilder].
@immutable
class MzColumnMenuRequest {
  /// A request for [column]'s menu at the global [position].
  const MzColumnMenuRequest({
    required this.column,
    required this.position,
    required this.controller,
  });

  /// The column the menu is for.
  final MzColumn column;

  /// Where the menu was asked for, in global coordinates.
  final Offset position;

  /// The table's screen state (its cursor, cell range and drafts), for
  /// entries that read or change it.
  final MzTableController controller;
}

/// The entries of a column menu: given the [request] and the table's
/// [defaults] (sections of sort, then pin entries), returns the sections to
/// show. Return [defaults] to keep them; add, remove or reorder entries
/// (built-in ones by [MzColumnMenuItem.action], an app's own with
/// [MzColumnMenuItem.custom]); or return an empty list for no menu.
typedef MzColumnMenuBuilder = List<List<MzColumnMenuItem>> Function(
  MzColumnMenuRequest request,
  List<List<MzColumnMenuItem>> defaults,
);

/// Builds an open column menu's panel for [details]: its sections of
/// entries, each chosen through [MzColumnMenuDetails.choose]. The table
/// places the panel at [MzColumnMenuDetails.position].
typedef MzColumnMenuWidgetBuilder = Widget Function(
  BuildContext context,
  MzColumnMenuDetails details,
);

/// A choice in the column menu.
enum MzColumnMenuAction {
  /// Sort the column ascending.
  sortAscending,

  /// Sort the column descending.
  sortDescending,

  /// Remove the column's sort.
  clearSort,

  /// Open the column's filter dialog ([MzColumnMenu.filterDialog]), which
  /// reports through `MzTableFiltering.onChanged`.
  filter,

  /// Clear the column's filter, asked through `MzTableFiltering.onChanged`
  /// (an empty `MzColumnFilterInput`).
  clearFilter,

  /// Group the rows by the column (after the columns grouped already),
  /// asked through `MzTableGrouping.onGroupingChanged`.
  group,

  /// Stop grouping by the column, asked through
  /// `MzTableGrouping.onGroupingChanged`.
  ungroup,

  /// Pin the column to the leading side.
  pinLeading,

  /// Pin the column to the trailing side.
  pinTrailing,

  /// Unpin the column.
  unpin,

  /// Pin every column shown up to and including this one to the leading
  /// side, asked through [MzTablePinning.onPinChanged].
  pinUpToHere,

  /// Unpin every leading column, asked through
  /// [MzTablePinning.onPinChanged].
  unpinLeading,

  /// Fit the column's width to its content, reported through
  /// `MzColumnResizing.onResize` as one end (reason fit), as a double tap
  /// on its resize handle does.
  autoFit,

  /// Fit every shown resizable column's width to its content, reported
  /// through `MzColumnResizing.onResize` as one end (reason fit).
  autoFitAll,

  /// Share the table's width among the shown resizable columns, keeping
  /// their proportions within their bounds, reported through
  /// `MzColumnResizing.onResize` as one end (reason fit).
  sizeToFit,

  /// Hide the column, asked through `MzColumnHiding.onChanged`
  /// (`MzColumnVisibilityChange`).
  hide,

  /// Minimize the column to a narrow strip, or restore it
  /// (`MzColumn.minimized`, asked through `MzColumnHiding.onChanged`,
  /// `MzColumnMinimizeChange`).
  minimize,

  /// Open the column chooser ([MzColumnMenu.columnChooser]), which reports
  /// through `MzColumnHiding.onChanged`.
  chooser,

  /// An app's own entry ([MzColumnMenuItem.custom]); choosing it runs
  /// [MzColumnMenuItem.onSelected].
  custom,
}

/// An entry of the column menu: [action] with its localized [label], or
/// an app's own entry ([MzColumnMenuItem.custom]).
@immutable
class MzColumnMenuItem {
  /// A built-in entry.
  ///
  /// [action] must not be [MzColumnMenuAction.custom]; use
  /// [MzColumnMenuItem.custom] for an entry of the app's own.
  const MzColumnMenuItem(this.action, this.label, {this.enabled = true})
    : assert(
        action != .custom,
        'MzColumnMenuItem: use MzColumnMenuItem.custom for a custom entry',
      ),
      onSelected = null;

  /// An app's own entry showing [label] that runs [onSelected] (which may
  /// return a future).
  const MzColumnMenuItem.custom(
    this.label, {
    required FutureOr<void> Function() this.onSelected,
    this.enabled = true,
  }) : action = .custom;

  /// What choosing it does.
  final MzColumnMenuAction action;

  /// Localized text ([MzTableLocalizations] for built-in entries).
  final String label;

  /// Runs a [MzColumnMenuAction.custom] entry; null for built-in ones.
  final FutureOr<void> Function()? onSelected;

  /// Whether it can be chosen now (a disabled entry shows greyed out).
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

/// An open column menu, as its panel ([MzColumnMenuWidgetBuilder]) gets
/// it: the column, where the menu opened and its sections of entries.
///
/// Like `MzTableContextMenuDetails` for the row menu: plain values and the
/// table's callbacks for them.
@immutable
class MzColumnMenuDetails {
  /// The menu of [column] at [position] with [sections].
  const MzColumnMenuDetails({
    required this.column,
    required this.position,
    required this.sections,
    required this.onChosen,
    required this.hide,
  });

  /// The column the menu is for.
  final MzColumn column;

  /// Where the menu opened, in global coordinates.
  final Offset position;

  /// The entries, in sections (a divider between two), none empty.
  final List<List<MzColumnMenuItem>> sections;

  /// Runs a chosen entry: the table's callback for a built-in one,
  /// [MzColumnMenuItem.onSelected] for a custom one.
  final ValueChanged<MzColumnMenuItem> onChosen;

  /// Closes the menu.
  final VoidCallback hide;

  /// Closes the menu and runs [item], when it is enabled.
  void choose(MzColumnMenuItem item) {
    if (!item.enabled) return;
    hide();
    onChosen(item);
  }

  @override
  String toString() => 'MzColumnMenuDetails(${column.id}, $position)';
}

/// The default sections of [column]'s menu: sort entries with [sorting]
/// ([sorted]: whether it sorts now), pin entries with [pins] ([shown]: its
/// pin where the table shows it, [hasLeadingPins]: whether any data
/// column shows pinned to the leading side), a group or ungroup entry when
/// [grouped] is not null (the grouping reports a change: whether the rows
/// are grouped by the column now), a clear filter entry when [filtered]
/// (the filtering reports a change), the fit entries when [fits] (the
/// resizing reports a change and the column resizes) and the minimize
/// and hide entries when [hides] (the hiding reports a change, and the
/// column allows it; [minimized]: whether it is a strip now), "Filter…"
/// when [filters] (the filtering reports a change, the column has a box
/// and the menu opens a filter dialog) and "Columns…" when [chooser]
/// (the hiding reports a change and the menu opens the chooser), in
/// the 1.x table's sections and order.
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

/// The change that pins column [id] of [shown] (the leaf columns in the
/// order they show, with the pins they show with) with [pin]; no pins
/// when it already is.
@internal
MzColumnPinChange mzPinChange(
  List<(MzColumn, MzColumnPin)> shown,
  Object id,
  MzColumnPin pin,
) => MzColumnPinChange({
  for (final (c, at) in shown)
    if (c.id == id && at != pin && c.pin != pin) id: pin,
});

/// The change that unpins every data column of [shown] pinned to the
/// leading side ("Unpin leading columns"); columns without
/// [MzColumnAction.pin] (the checkbox and row number columns) keep theirs.
@internal
MzColumnPinChange mzUnpinLeadingChange(List<(MzColumn, MzColumnPin)> shown) =>
    MzColumnPinChange({
      for (final (c, at) in shown)
        if (at == .leading && c.can(.pin)) c.id: .none,
    });

/// The change that pins [shown]'s columns up to and including [id] ("Pin
/// up to here"): every column shown before it, and it, pinned to the
/// leading side, and leading columns shown after it unpinned. When that
/// would change the order the newly pinned columns show in, they move to
/// the front of [order] (every leaf id, in the app's order) as they show.
/// Trailing pins stay. Null when [id] is not shown or is pinned to the
/// trailing side.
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

/// The column chooser the column menu opened ([MzColumnMenuAction.chooser])
/// from `column`'s menu: screen state while it shows in the table's menu
/// anchor, which builds it from the table as it is (the app's columns now).
@internal
typedef MzColumnDialog = ({Object column});

/// Builds the open column [dialog] from the table as it is now.
@internal
typedef MzColumnDialogBuilder = Widget Function(
  BuildContext context,
  MzColumnDialog dialog,
);

/// The open column menu in the overlay of the table's `RawMenuAnchor`:
/// [panel] placed at [anchor] (overlay coordinates), moved in to fit, as a
/// desktop text selection toolbar is.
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

/// The plain column menu panel (no [MzTableSlots.columnMenuBuilder] in
/// scope): [details]'s sections in a [MzPlainMenuPanel].
@internal
class MzPlainColumnMenu extends StatelessWidget {
  /// The panel of [details].
  const MzPlainColumnMenu({required this.details, super.key});

  /// The open menu.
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

/// An entry of a [MzPlainMenuPanel]: its `label`, chosen with its
/// `onPressed` (disabled when null).
@internal
typedef MzPlainMenuEntry = ({String label, VoidCallback? onPressed});

/// The panel of the table's plain menus (the column menu, the widgets
/// layer's `MzTableContextMenu`): [sections] in the table's colours, a
/// line between two (an empty one is left out). The first enabled entry
/// takes the focus as it opens; the arrows move it, Enter or Space
/// chooses and Escape closes the menu (the anchor's).
@internal
class MzPlainMenuPanel extends StatelessWidget {
  /// The panel of [sections].
  const MzPlainMenuPanel({required this.sections, super.key});

  /// The entries, in groups.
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

/// A plain button of the table's own menus and dialogs: [child] in the
/// table's colours, lit while hovered or focused, run by a tap, Enter or
/// Space (the keys of its panel). [checked] makes it a checkbox to
/// screen readers (a column chooser's entry).
@internal
class MzPlainButton extends StatefulWidget {
  /// A button showing [child] that runs [onPressed] (disabled when null).
  const MzPlainButton({
    required this.child,
    required this.onPressed,
    super.key,
    this.autofocus = false,
    this.checked,
  });

  /// What the button shows.
  final Widget child;

  /// Runs when it is pressed; null disables it.
  final VoidCallback? onPressed;

  /// Whether it takes the focus as it mounts.
  final bool autofocus;

  /// Whether a checkbox it stands for is checked; null for a plain button.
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
