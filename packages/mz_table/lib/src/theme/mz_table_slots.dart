/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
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

/// Builds the bubble of a painted cell's tooltip showing [message]; the
/// table fades it in and out (the `RawTooltip`'s animation) and keeps it
/// off the pointer's way.
typedef MzTooltipBuilder = Widget Function(
  BuildContext context,
  String message,
);

/// Shows a date picker for a date cell's editor and completes with the
/// date picked, or null when it closed without one.
typedef MzShowDatePicker = Future<DateTime?> Function(
  BuildContext context,
  MzDatePickerDetails details,
);

/// Shows the column menu's value checklist of [details] on a route
/// ([MzTableSlots.showFilterDialog]); completes when it closes.
typedef MzShowColumnFilter = Future<void> Function(
  BuildContext context,
  MzColumnFilterDetails details,
);

/// Shows the column menu's dialog with the filter box of [field] on a
/// route ([MzTableSlots.showFilterBox]); completes when it closes.
typedef MzShowFilterBox = Future<void> Function(
  BuildContext context,
  MzColumnFilterField field,
);

/// Draws a filter row's typed box around its text from [details]
/// ([MzTableSlots.filterBoxBuilder]).
typedef MzFilterBoxBuilder = Widget Function(
  BuildContext context,
  MzFilterBoxDetails details,
);

/// What a typed filter box shows ([MzFilterBoxBuilder]): the box's
/// [child] (its `EditableText`) for [field], with its [hint] while it is
/// [empty]. The box keeps the text, the keys and the reports; the builder
/// only draws, as `InputDecorator` draws around a `TextField`'s
/// `EditableText` (and as [MzCellEditorBoxDetails] is for a cell editor),
/// and may report through [MzColumnFilterField.onChanged] (a date range
/// picker).
@immutable
class MzFilterBoxDetails {
  /// The box of [field] around [child].
  const MzFilterBoxDetails({
    required this.field,
    required this.hint,
    required this.child,
    this.empty = false,
  });

  /// The column's filter box: its kind, input, validity and reports.
  final MzColumnFilterField field;

  /// The localized hint ("Contains…", a number or date range).
  final String hint;

  /// Whether the box holds no text (the hint shows).
  final bool empty;

  /// The box's text widget.
  final Widget child;
}

/// Builds the box of a cell editor around its value from [details]
/// ([MzTableSlots.editorBoxBuilder]).
typedef MzCellEditorBoxBuilder = Widget Function(
  BuildContext context,
  MzCellEditorBoxDetails details,
);

/// Builds the checkbox of a yes / no cell editor showing [value];
/// [onChanged] commits (null: the checkbox only shows the value, a row's
/// other editor).
typedef MzCheckboxBuilder = Widget Function(
  BuildContext context,
  // A builder's value is positional, as in ValueWidgetBuilder.
  // ignore: avoid_positional_boolean_parameters
  bool value,
  ValueChanged<bool?>? onChanged,
);

/// What the box of a cell editor shows ([MzCellEditorBoxBuilder]): the
/// editor's [child] (a text editor's `EditableText`, a date's or choice's
/// label, a checkbox) in the look of its [style] and state. The editor
/// places the box in the cell ([MzCellEditorStyle.padding] and
/// alignment), handles its keys and taps, and reports; the box only
/// draws, as `InputDecorator` draws around a `TextField`'s
/// `EditableText`.
@immutable
class MzCellEditorBoxDetails {
  /// The box of a [kind] editor around [child].
  const MzCellEditorBoxDetails({
    required this.kind,
    required this.child,
    this.style,
    this.focused = false,
    this.error = false,
    this.empty = false,
  });

  /// The editor's kind.
  final MzCellEditorKind kind;

  /// The editor's look: the theme's style for [kind] with the editor's own
  /// on top; null for none (a dense, borderless box).
  final MzCellEditorStyle? style;

  /// Whether the editor has the keyboard.
  final bool focused;

  /// Whether the value is invalid (the editor shows the message).
  final bool error;

  /// Whether the editor shows no value (an empty text).
  final bool empty;

  /// The editor's value widget.
  final Widget child;
}

/// What a date editor's picker opens on ([MzShowDatePicker]).
@immutable
class MzDatePickerDetails {
  /// A picker on [initialDate], between [firstDate] and [lastDate].
  const MzDatePickerDetails({
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
  });

  /// The date it opens on: the cell's, else today's (inside the range).
  final DateTime initialDate;

  /// The earliest date it offers.
  final DateTime firstDate;

  /// The latest date it offers.
  final DateTime lastDate;

  @override
  bool operator ==(Object other) =>
      other is MzDatePickerDetails &&
      other.initialDate == initialDate &&
      other.firstDate == firstDate &&
      other.lastDate == lastDate;

  @override
  int get hashCode => Object.hash(initialDate, firstDate, lastDate);
}

/// Builds the list a choice cell editor opens from [details]
/// ([MzTableSlots.choicePickerBuilder]); the editor places it under the
/// cell.
typedef MzChoicePickerBuilder = Widget Function(
  BuildContext context,
  MzChoicePickerDetails details,
);

/// What a choice editor's list offers ([MzChoicePickerBuilder]): its
/// [labels] in order, the [current] one and where a pick reports.
///
/// Like `MzColumnMenuDetails` for the column menu: plain values and the
/// editor's callback for them. The list takes the focus on the current
/// option (the first without one) so the arrows and Enter work at once.
@immutable
class MzChoicePickerDetails {
  /// The list of [labels] with [current] chosen now.
  const MzChoicePickerDetails({
    required this.labels,
    required this.current,
    required this.onPicked,
  });

  /// The options' labels, in order.
  final List<String> labels;

  /// The index of the current option in [labels], or null for none.
  final int? current;

  /// Picks the option at an index of [labels]: the editor commits it and
  /// closes the list.
  final ValueChanged<int> onPicked;
}

/// The looks of the built-in UI of the tables below it: the column menu
/// and the dialogs it opens (the filter dialogs and the column chooser),
/// the columns panel and its side sheet, the tooltip bubble, the swipe
/// action strip, the filter row's typed boxes, the cell editors' boxes,
/// checkbox, choice list and date picker, the group chips and the
/// scrollbars. A null slot keeps the table's plain look, built with the
/// widgets layer alone (a `RawMenuAnchor` menu, a plain bubble, a plain
/// strip, the date typed as text), or shows nothing where the table has
/// none (the dialogs, the side sheet, the columns panel).
///
/// Follows [ScrollConfiguration], an inherited widget that carries the
/// builders of a scroll view's parts (`ScrollBehavior.buildScrollbar`):
/// the table theme ([MzTableTheme]) holds values only. `MzMaterialTableTheme`
/// (`package:mz_table/material.dart`) provides Material's slots.
///
/// The nearest [MzTableSlots] wins; [MzTableSlots.merge] adds slots to
/// those already in scope. An [InheritedTheme], as [IconTheme] is: the
/// routes a table opens (`showDialog`, `showMenu`) carry its slots
/// ([InheritedTheme.capture]), so a dialog opened from a table shows the
/// table's looks.
class MzTableSlots extends InheritedTheme {
  /// The slots of the tables in [child].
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

  /// [child] with the given slots over the ones already in scope: a null
  /// slot keeps the outer one, as `IconTheme.merge` keeps the outer
  /// values.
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

  /// The nearest [MzTableSlots] above [context], or null.
  static MzTableSlots? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MzTableSlots>();

  /// Builds the column menu's panel ([MzSliverTable.columnMenu]); a plain
  /// list of its entries when null.
  final MzColumnMenuWidgetBuilder? columnMenuBuilder;

  /// Builds the bubble of a painted cell's tooltip; the table's plain
  /// bubble when null.
  final MzTooltipBuilder? tooltipBuilder;

  /// Builds the action strip a row swipe reveals
  /// ([MzSliverTable.rowSwiping]); a plain strip of the actions on their
  /// colours when null.
  final MzSwipeActionsBuilder? swipeActionsBuilder;

  /// Shows the picker of a date cell's editor; without it a date is typed
  /// (ISO text).
  final MzShowDatePicker? showDatePicker;

  /// Builds the box of every cell editor (text, number, date, choice,
  /// checkbox) around its value; the style's own box
  /// ([MzCellEditorStyle]) when null.
  final MzCellEditorBoxBuilder? editorBoxBuilder;

  /// Builds the checkbox of the yes / no editor; the table's painted
  /// checkbox when null.
  final MzCheckboxBuilder? checkboxBuilder;

  /// Builds the tables' scrollbars (`MzTableScrollbars.builder` wins for
  /// a table); the table's own `RawScrollbar` when null.
  final MzScrollbarBuilder? scrollbarBuilder;

  /// Shows the column menu's "Filter…" value checklist
  /// ([MzColumnMenu.checklist]) on a route, as `showDialog` does; with
  /// too many values to list, a "contains" field. None when null.
  final MzShowColumnFilter? showFilterDialog;

  /// Shows the column menu's "Filter…" dialog without a value checklist
  /// (or without counts to list): the column's filter box, which reports
  /// as it is used, on a route, as `showDialog` does. None when null.
  final MzShowFilterBox? showFilterBox;

  /// Draws the filter row's typed boxes (text, number, date) around their
  /// text ([MzFilterBoxDetails]), as `InputDecorator` draws around a
  /// `TextField`'s `EditableText`; the table's plain box when null.
  final MzFilterBoxBuilder? filterBoxBuilder;

  /// Builds the filter row's non-typed inputs (such as set checklists and
  /// boolean dropdowns) when [MzTableFiltering.inputBuilder] returns null;
  /// returning null falls back to the table's built-in typed box.
  final MzColumnFilterFieldBuilder? filterInputBuilder;

  /// Builds the column menu's column chooser ([MzColumnMenu.columnChooser])
  /// from the columns panel's details (visibility only, and
  /// [MzColumnPanelDetails.onClose] closes it), centred over a barrier in
  /// the table's menu anchor; none when null.
  final MzColumnPanelBuilder? columnChooserBuilder;

  /// Builds a [MzColumnPanel] that has no builder of its own; nothing when
  /// null.
  final MzColumnPanelBuilder? columnPanelBuilder;

  /// Shows the side sheet [showMzColumnPanel] opens; none when null.
  final MzShowSideSheet? showSideSheet;

  /// Builds the list a choice cell editor opens; the editor's plain list
  /// when null.
  final MzChoicePickerBuilder? choicePickerBuilder;

  /// Builds a group panel's chips ([MzGroupChip]) and the chip a column
  /// dragged to it shows; a plain chip in the table's colours when null.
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

  @override
  bool updateShouldNotify(MzTableSlots oldWidget) =>
      columnMenuBuilder != oldWidget.columnMenuBuilder ||
      tooltipBuilder != oldWidget.tooltipBuilder ||
      swipeActionsBuilder != oldWidget.swipeActionsBuilder ||
      showDatePicker != oldWidget.showDatePicker ||
      editorBoxBuilder != oldWidget.editorBoxBuilder ||
      checkboxBuilder != oldWidget.checkboxBuilder ||
      scrollbarBuilder != oldWidget.scrollbarBuilder ||
      showFilterDialog != oldWidget.showFilterDialog ||
      showFilterBox != oldWidget.showFilterBox ||
      filterBoxBuilder != oldWidget.filterBoxBuilder ||
      filterInputBuilder != oldWidget.filterInputBuilder ||
      columnChooserBuilder != oldWidget.columnChooserBuilder ||
      columnPanelBuilder != oldWidget.columnPanelBuilder ||
      showSideSheet != oldWidget.showSideSheet ||
      choicePickerBuilder != oldWidget.choicePickerBuilder ||
      groupChipBuilder != oldWidget.groupChipBuilder;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    void has(String name, Function? fn) =>
        properties.add(ObjectFlagProperty<Function>.has(name, fn));
    has('columnMenuBuilder', columnMenuBuilder);
    has('tooltipBuilder', tooltipBuilder);
    has('swipeActionsBuilder', swipeActionsBuilder);
    has('showDatePicker', showDatePicker);
    has('editorBoxBuilder', editorBoxBuilder);
    has('checkboxBuilder', checkboxBuilder);
    has('scrollbarBuilder', scrollbarBuilder);
    has('showFilterDialog', showFilterDialog);
    has('showFilterBox', showFilterBox);
    has('filterBoxBuilder', filterBoxBuilder);
    has('filterInputBuilder', filterInputBuilder);
    has('columnChooserBuilder', columnChooserBuilder);
    has('columnPanelBuilder', columnPanelBuilder);
    has('showSideSheet', showSideSheet);
    has('choicePickerBuilder', choicePickerBuilder);
    has('groupChipBuilder', groupChipBuilder);
  }
}
