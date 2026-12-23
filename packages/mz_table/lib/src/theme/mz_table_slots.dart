/// @docImport 'package:material_ui/material_ui.dart';
/// @docImport 'package:mz_table/src/material/mz_material_table_slots.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column_menu.dart';
import 'package:mz_table/src/columns/mz_column_panel.dart';
import 'package:mz_table/src/editing/mz_cell_editor_theme.dart';
import 'package:mz_table/src/editing/mz_cell_editors.dart'
    show MzCellEditorKind;
import 'package:mz_table/src/filtering/mz_table_filtering.dart';
import 'package:mz_table/src/filtering/mz_value_checklist.dart';
import 'package:mz_table/src/grouping/mz_table_group_panel.dart';
import 'package:mz_table/src/rows/mz_row_swiping.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart';

/// Signature for a builder that renders the tooltip bubble of a painted cell
/// displaying [message].
///
/// The table handles fade-in and fade-out transitions via [RawTooltip] and
/// positions the bubble away from the pointer.
typedef MzTooltipBuilder = Widget Function(
  BuildContext context,
  String message,
);

/// Signature for a callback that presents a date picker for a date cell editor.
///
/// Completes with the selected [DateTime], or `null` if the picker closes
/// without a selection. The date is taken as it stands, at midnight too. A
/// picker that asks for a calendar day alone completes with
/// [MzDatePickerDetails.valueOn] of that day: the cell then keeps its time of
/// day and its time zone. In a column whose cells show no time of day, a date
/// at midnight is such a day as well.
typedef MzShowDatePicker = Future<DateTime?> Function(
  BuildContext context,
  MzDatePickerDetails details,
);

/// Signature for a callback that presents the column menu's value checklist
/// dialog for [details] on a route.
///
/// Completes when the dialog closes. See [MzTableSlots.showFilterDialog].
typedef MzShowColumnFilter = Future<void> Function(
  BuildContext context,
  MzColumnFilterDetails details,
);

/// Signature for a callback that presents the column menu's filter dialog
/// containing the filter box for [field] on a route.
///
/// Completes when the dialog closes. See [MzTableSlots.showFilterBox].
typedef MzShowFilterBox = Future<void> Function(
  BuildContext context,
  MzColumnFilterField field,
);

/// Signature for a builder that decorates a filter row's typed input box from
/// [details].
///
/// See [MzTableSlots.filterBoxBuilder].
typedef MzFilterBoxBuilder = Widget Function(
  BuildContext context,
  MzFilterBoxDetails details,
);

/// State and content passed to an [MzFilterBoxBuilder] to decorate a typed
/// filter input box.
///
/// Supplies the underlying [child] (an [EditableText]) for [field], its
/// localized [hint], and whether it is [empty]. The table owns the text
/// controller, keyboard handling, and change reporting; the builder supplies
/// visual framing much like [InputDecorator] wraps a [TextField]'s
/// [EditableText] (and like [MzCellEditorBoxDetails] for cell editors), and may
/// report programmatic values through [MzColumnFilterField.onChanged] (for
/// example, from a date range picker).
///
/// See also:
///
///  * [MzTableSlots.filterBoxBuilder], which installs the box builder.
///  * [MzCellEditorBoxDetails], the corresponding details object for cell
///    editors.
@immutable
class MzFilterBoxDetails {
  /// Creates an [MzFilterBoxDetails] describing a filter box for [field]
  /// wrapping [child].
  const MzFilterBoxDetails({
    required this.field,
    required this.hint,
    required this.child,
    this.empty = false,
  });

  /// The column's filter field metadata, current input, validity, and change
  /// callbacks.
  final MzColumnFilterField field;

  /// The localized placeholder hint shown when [empty] is `true`.
  final String hint;

  /// Whether the input currently contains no text and should display [hint].
  final bool empty;

  /// The editable text widget to place inside the decorated box.
  final Widget child;
}

/// Signature for a builder that decorates a cell editor around its value widget
/// from [details].
///
/// See [MzTableSlots.editorBoxBuilder].
typedef MzCellEditorBoxBuilder = Widget Function(
  BuildContext context,
  MzCellEditorBoxDetails details,
);

/// Signature for a builder that renders the checkbox of a boolean cell editor
/// displaying [value], `null` for a cell with no value (indeterminate).
///
/// Calling [onChanged] commits a new boolean value. When [onChanged] is `null`,
/// the checkbox is read-only (for example, in an inactive cell of a row edit).
typedef MzCheckboxBuilder = Widget Function(
  BuildContext context,
  // A builder's value is positional, as in ValueWidgetBuilder.
  // ignore: avoid_positional_boolean_parameters
  bool? value,
  ValueChanged<bool?>? onChanged,
);

/// State and content passed to an [MzCellEditorBoxBuilder] to decorate a
/// built-in cell editor.
///
/// Supplies the editor's value widget [child] (such as an [EditableText], a
/// date or choice label, or a checkbox) together with its resolved [style] and
/// interaction flags. The editor itself handles positioning
/// ([MzCellEditorStyle.padding] and [MzCellEditorStyle.alignment]), keyboard
/// shortcuts, pointer events, and commit/cancel reporting; the builder supplies
/// visual framing much like [InputDecorator] frames a [TextField]'s
/// [EditableText].
///
/// See also:
///
///  * [MzTableSlots.editorBoxBuilder], which installs the editor box builder.
///  * [MzCellEditorStyle], which describes the box's visual attributes.
@immutable
class MzCellEditorBoxDetails {
  /// Creates an [MzCellEditorBoxDetails] describing the box for a [kind] editor
  /// wrapping [child].
  const MzCellEditorBoxDetails({
    required this.kind,
    required this.child,
    this.style,
    this.focused = false,
    this.error = false,
    this.empty = false,
  });

  /// The kind of built-in editor being decorated.
  final MzCellEditorKind kind;

  /// The resolved editor style (the theme's style for [kind] merged with the
  /// editor's own style), or `null` for a dense borderless box.
  final MzCellEditorStyle? style;

  /// Whether the editor currently holds keyboard focus.
  final bool focused;

  /// Whether the current draft value has a validation error.
  final bool error;

  /// Whether the editor currently displays an empty value.
  final bool empty;

  /// The editor's inner value widget to place inside the decorated box.
  final Widget child;
}

/// Date bounds and initial selection passed to an [MzShowDatePicker] callback.
///
/// See also:
///
///  * [MzShowDatePicker], which displays a picker using these bounds.
///  * [MzTableSlots.showDatePicker], which installs the date picker slot.
@immutable
class MzDatePickerDetails {
  /// Creates an [MzDatePickerDetails] starting on [initialDate] within the
  /// range `[firstDate, lastDate]`.
  const MzDatePickerDetails({
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
    this.valueOn = _itself,
  });

  static DateTime _itself(DateTime day) => day;

  /// The initially highlighted date: the cell's current value, or today's date
  /// clamped inside `[firstDate, lastDate]`.
  final DateTime initialDate;

  /// The earliest selectable date offered by the picker.
  final DateTime firstDate;

  /// The latest selectable date offered by the picker.
  final DateTime lastDate;

  /// Returns the cell's date moved to the calendar day of `day`: the day the
  /// cell then shows, in the zone and at the time of day the cell has.
  ///
  /// A picker that asks for a day alone completes with it, so that the cell
  /// keeps its time of day also in a column that shows one. It may ask for
  /// other days before, or for the same day again. Returns `day` itself for a
  /// cell without a date. Not compared by `==`.
  final DateTime Function(DateTime day) valueOn;

  @override
  bool operator ==(Object other) =>
      other is MzDatePickerDetails &&
      other.initialDate == initialDate &&
      other.firstDate == firstDate &&
      other.lastDate == lastDate;

  @override
  int get hashCode => Object.hash(initialDate, firstDate, lastDate);
}

/// Signature for a builder that renders the dropdown list opened by a choice
/// cell editor from [details].
///
/// The editor anchors and positions the returned widget beneath the cell. See
/// [MzTableSlots.choicePickerBuilder].
typedef MzChoicePickerBuilder = Widget Function(
  BuildContext context,
  MzChoicePickerDetails details,
);

/// Options and selection callback passed to an [MzChoicePickerBuilder] when a
/// choice cell editor opens its dropdown list.
///
/// Parallel to [MzColumnMenuDetails], this carries plain option strings and a
/// selection callback. The list typically focuses [current] (or index `0` when
/// [current] is `null`) so arrow keys and Enter work immediately.
///
/// See also:
///
///  * [MzChoicePickerBuilder], which builds the picker UI from these details.
///  * [MzTableSlots.choicePickerBuilder], which installs the choice picker
///    slot.
@immutable
class MzChoicePickerDetails {
  /// Creates an [MzChoicePickerDetails] offering [labels] with [current]
  /// selected and reporting picks to [onPicked].
  const MzChoicePickerDetails({
    required this.labels,
    required this.current,
    required this.onPicked,
  });

  /// The display labels of the available choices, in order.
  final List<String> labels;

  /// The zero-based index of the currently selected option in [labels], or
  /// `null` if no option matches the current value.
  final int? current;

  /// Callback that selects the option at the given index in [labels],
  /// committing the value and closing the list.
  final ValueChanged<int> onPicked;
}

/// Provides design-system widget builders and modal route launchers for
/// descendant [MzTable] and [MzSliverTable] widgets.
///
/// Covers every built-in UI surface a table renders: the column menu and its
/// filter and column-chooser dialogs, the columns panel and side sheet, cell
/// tooltip bubbles, row swipe action strips, filter row boxes and non-typed
/// inputs, cell editor boxes, checkboxes, choice pickers, date pickers, group
/// panel chips, and scrollbars.
///
/// Any slot left `null` falls back to the table's widgets-only default
/// (such as a [RawMenuAnchor] menu, a plain tooltip bubble, a plain swipe
/// strip, or ISO text entry for dates), or omits the UI where no widgets-only
/// fallback exists (dialogs, side sheets, and the columns panel).
///
/// Analogous to [ScrollConfiguration], [MzTableSlots] carries builders while
/// [MzTableTheme] carries value-only theme data. Material applications can
/// populate these slots via [MzMaterialTableTheme] and [MzMaterialTableSlots].
///
/// The nearest enclosing [MzTableSlots] takes precedence; [MzTableSlots.merge]
/// overlays individual slots onto an enclosing scope. Because [MzTableSlots]
/// extends [InheritedTheme], routes opened from inside a table (such as
/// [showDialog] and [showMenu]) inherit its slots via
/// [InheritedTheme.capture].
///
/// ```dart
/// MzTableSlots.merge(
///   tooltipBuilder: (context, message) => DecoratedBox(
///     decoration: const BoxDecoration(
///       color: Color(0xE6222222),
///       borderRadius: BorderRadius.all(Radius.circular(4)),
///     ),
///     child: Padding(
///       padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
///       child: Text(message),
///     ),
///   ),
///   child: table,
/// )
/// ```
///
/// See also:
///
///  * [MzTableTheme], which provides value-only styling defaults to descendant
///    tables.
///  * [MzMaterialTableTheme], which installs Material's [MzMaterialTableSlots]
///    for a subtree or app.
class MzTableSlots extends InheritedTheme {
  /// Creates an [MzTableSlots] providing the given UI builders to descendant
  /// tables in [child].
  const MzTableSlots({
    required super.child,
    super.key,
    this.columnMenuBuilder,
    this.tooltipBuilder,
    this.swipeActionsBuilder,
    this.showDatePicker,
    this.editorBoxBuilder,
    this.checkboxBuilder,
    this.scrollbarBuilder,
    this.showFilterDialog,
    this.showFilterBox,
    this.filterBoxBuilder,
    this.filterInputBuilder,
    this.columnChooserBuilder,
    this.columnPanelBuilder,
    this.showSideSheet,
    this.choicePickerBuilder,
    this.groupChipBuilder,
  });

  /// Creates a widget that overlays the non-null slot builders onto the
  /// nearest enclosing [MzTableSlots] and applies the result to [child].
  ///
  /// Any slot omitted or `null` preserves the corresponding slot from the
  /// ancestor [MzTableSlots], mirroring [IconTheme.merge].
  static Widget merge({
    required Widget child,
    Key? key,
    MzColumnMenuWidgetBuilder? columnMenuBuilder,
    MzTooltipBuilder? tooltipBuilder,
    MzSwipeActionsBuilder? swipeActionsBuilder,
    MzShowDatePicker? showDatePicker,
    MzCellEditorBoxBuilder? editorBoxBuilder,
    MzCheckboxBuilder? checkboxBuilder,
    MzScrollbarBuilder? scrollbarBuilder,
    MzShowColumnFilter? showFilterDialog,
    MzShowFilterBox? showFilterBox,
    MzFilterBoxBuilder? filterBoxBuilder,
    MzColumnFilterFieldBuilder? filterInputBuilder,
    MzColumnPanelBuilder? columnChooserBuilder,
    MzColumnPanelBuilder? columnPanelBuilder,
    MzShowSideSheet? showSideSheet,
    MzChoicePickerBuilder? choicePickerBuilder,
    MzGroupChipBuilder? groupChipBuilder,
  }) => Builder(
    key: key,
    builder: (context) {
      final outer = maybeOf(context);
      return MzTableSlots(
        columnMenuBuilder: columnMenuBuilder ?? outer?.columnMenuBuilder,
        tooltipBuilder: tooltipBuilder ?? outer?.tooltipBuilder,
        swipeActionsBuilder: swipeActionsBuilder ?? outer?.swipeActionsBuilder,
        showDatePicker: showDatePicker ?? outer?.showDatePicker,
        editorBoxBuilder: editorBoxBuilder ?? outer?.editorBoxBuilder,
        checkboxBuilder: checkboxBuilder ?? outer?.checkboxBuilder,
        scrollbarBuilder: scrollbarBuilder ?? outer?.scrollbarBuilder,
        showFilterDialog: showFilterDialog ?? outer?.showFilterDialog,
        showFilterBox: showFilterBox ?? outer?.showFilterBox,
        filterBoxBuilder: filterBoxBuilder ?? outer?.filterBoxBuilder,
        filterInputBuilder: filterInputBuilder ?? outer?.filterInputBuilder,
        columnChooserBuilder:
            columnChooserBuilder ?? outer?.columnChooserBuilder,
        columnPanelBuilder: columnPanelBuilder ?? outer?.columnPanelBuilder,
        showSideSheet: showSideSheet ?? outer?.showSideSheet,
        choicePickerBuilder: choicePickerBuilder ?? outer?.choicePickerBuilder,
        groupChipBuilder: groupChipBuilder ?? outer?.groupChipBuilder,
        child: child,
      );
    },
  );

  /// Returns the closest [MzTableSlots] ancestor enclosing [context], or `null`
  /// if none exists.
  ///
  /// Registers [context] as a dependent of the ancestor [MzTableSlots].
  static MzTableSlots? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MzTableSlots>();

  /// Builder for the column menu panel ([MzSliverTable.columnMenu]).
  ///
  /// Defaults to `null`, which renders a plain widgets-layer list of entries.
  final MzColumnMenuWidgetBuilder? columnMenuBuilder;

  /// Builder for the tooltip bubble shown on painted cells.
  ///
  /// Defaults to `null`, which renders the table's plain tooltip bubble.
  final MzTooltipBuilder? tooltipBuilder;

  /// Builder for the action strip revealed when swiping a row
  /// ([MzSliverTable.rowSwiping]).
  ///
  /// Defaults to `null`, which renders a plain strip of actions using their
  /// configured colors.
  final MzSwipeActionsBuilder? swipeActionsBuilder;

  /// Callback that presents a date picker for date cell editors.
  ///
  /// Defaults to `null`, in which case dates are entered as ISO text.
  final MzShowDatePicker? showDatePicker;

  /// Builder for the visual container around every built-in cell editor (text,
  /// number, date, choice, and checkbox).
  ///
  /// Defaults to `null`, which renders the box directly from
  /// [MzCellEditorStyle].
  final MzCellEditorBoxBuilder? editorBoxBuilder;

  /// Builder for the checkbox rendered inside boolean cell editors.
  ///
  /// Defaults to `null`, which renders the table's painted checkbox.
  final MzCheckboxBuilder? checkboxBuilder;

  /// Builder for the table's scrollbars.
  ///
  /// Per-table [MzTableScrollbars.builder] takes precedence over this slot.
  /// Defaults to `null`, which falls back to [RawScrollbar].
  final MzScrollbarBuilder? scrollbarBuilder;

  /// Callback that presents the column menu's value checklist dialog
  /// ([MzColumnMenu.checklist]) on a route, such as via [showDialog].
  ///
  /// When there are too many distinct values to list, the dialog shows a
  /// "contains" input instead. Defaults to `null`, which provides no checklist
  /// dialog.
  final MzShowColumnFilter? showFilterDialog;

  /// Callback that presents the column menu's non-checklist filter dialog on a
  /// route, such as via [showDialog].
  ///
  /// Displays the column's filter input box and reports changes as the input is
  /// edited. Defaults to `null`, which provides no filter box dialog.
  final MzShowFilterBox? showFilterBox;

  /// Builder that decorates the filter row's typed input boxes (text, number,
  /// and date) from [MzFilterBoxDetails].
  ///
  /// Serves the same framing role that [InputDecorator] performs for a
  /// [TextField]'s [EditableText]. Defaults to `null`, which renders the
  /// table's plain box.
  final MzFilterBoxBuilder? filterBoxBuilder;

  /// Builder for non-typed filter row inputs (such as set checklists and
  /// boolean dropdowns) consulted when [MzTableFiltering.inputBuilder] returns
  /// `null`.
  ///
  /// Returning `null` falls back to the table's built-in typed filter box.
  /// Defaults to `null`.
  final MzColumnFilterFieldBuilder? filterInputBuilder;

  /// Builder for the column menu's column chooser
  /// ([MzColumnMenu.columnChooser]).
  ///
  /// Receives [MzColumnPanelDetails] configured for visibility toggles with
  /// [MzColumnPanelDetails.onClose] closing the chooser, centered over a
  /// barrier in the table's menu anchor. Defaults to `null`, which provides no
  /// column chooser.
  final MzColumnPanelBuilder? columnChooserBuilder;

  /// Builder for an [MzColumnPanel] that does not specify its own builder.
  ///
  /// Defaults to `null`, which renders nothing.
  final MzColumnPanelBuilder? columnPanelBuilder;

  /// Callback that presents the side sheet opened by [showMzColumnPanel].
  ///
  /// Defaults to `null`, which provides no side sheet.
  final MzShowSideSheet? showSideSheet;

  /// Builder for the dropdown option list opened by choice cell editors.
  ///
  /// A press outside the list closes it: wrap a popup that the list shows in an
  /// overlay of its own in a `TapRegion` with the `groupId`
  /// `MenuController.maybeOf(context)`, so that a press on it counts as inside.
  ///
  /// Defaults to `null`, which renders the editor's plain option list.
  final MzChoicePickerBuilder? choicePickerBuilder;

  /// Builder for chips displayed in a group panel ([MzGroupChip]) and for the
  /// chip preview shown while dragging a column onto the panel.
  ///
  /// Defaults to `null`, which renders a plain chip using the table's colors.
  final MzGroupChipBuilder? groupChipBuilder;

  @override
  Widget wrap(BuildContext context, Widget child) => MzTableSlots(
    columnMenuBuilder: columnMenuBuilder,
    tooltipBuilder: tooltipBuilder,
    swipeActionsBuilder: swipeActionsBuilder,
    showDatePicker: showDatePicker,
    editorBoxBuilder: editorBoxBuilder,
    checkboxBuilder: checkboxBuilder,
    scrollbarBuilder: scrollbarBuilder,
    showFilterDialog: showFilterDialog,
    showFilterBox: showFilterBox,
    filterBoxBuilder: filterBoxBuilder,
    filterInputBuilder: filterInputBuilder,
    columnChooserBuilder: columnChooserBuilder,
    columnPanelBuilder: columnPanelBuilder,
    showSideSheet: showSideSheet,
    choicePickerBuilder: choicePickerBuilder,
    groupChipBuilder: groupChipBuilder,
    child: child,
  );

  // Every slot by its name.
  Map<String, Function?> get _slots => {
    'columnMenuBuilder': columnMenuBuilder,
    'tooltipBuilder': tooltipBuilder,
    'swipeActionsBuilder': swipeActionsBuilder,
    'showDatePicker': showDatePicker,
    'editorBoxBuilder': editorBoxBuilder,
    'checkboxBuilder': checkboxBuilder,
    'scrollbarBuilder': scrollbarBuilder,
    'showFilterDialog': showFilterDialog,
    'showFilterBox': showFilterBox,
    'filterBoxBuilder': filterBoxBuilder,
    'filterInputBuilder': filterInputBuilder,
    'columnChooserBuilder': columnChooserBuilder,
    'columnPanelBuilder': columnPanelBuilder,
    'showSideSheet': showSideSheet,
    'choicePickerBuilder': choicePickerBuilder,
    'groupChipBuilder': groupChipBuilder,
  };

  @override
  bool updateShouldNotify(MzTableSlots oldWidget) =>
      !mapEquals(_slots, oldWidget._slots);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    _slots.forEach(
      (name, slot) =>
          properties.add(ObjectFlagProperty<Function>.has(name, slot)),
    );
  }
}
