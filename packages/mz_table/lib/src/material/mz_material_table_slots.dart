/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' as material show showDatePicker;
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/src/cells/mz_cell_style.dart';
import 'package:mz_table/src/columns/mz_column_menu.dart';
import 'package:mz_table/src/columns/mz_column_panel.dart';
import 'package:mz_table/src/editing/mz_cell_editor_theme.dart';
import 'package:mz_table/src/editing/mz_cell_editors.dart';
import 'package:mz_table/src/filtering/mz_table_filtering.dart';
import 'package:mz_table/src/filtering/mz_value_checklist.dart';
import 'package:mz_table/src/grouping/mz_table_group_panel.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/material/mz_material_filter_dialog.dart';
import 'package:mz_table/src/material/mz_material_panels.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart';
import 'package:mz_table/src/theme/mz_table_slots.dart';
import 'package:mz_table/src/theme/mz_table_theme.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart';

/// Material Design slot builders for [MzTableSlots].
///
/// Supplies Material implementations for the table's built-in UI surfaces:
/// column menus ([PopupMenuTheme]), filter and column-chooser dialogs, the
/// columns panel and side sheet, tooltip bubbles ([TooltipTheme]), cell editor
/// boxes ([InputDecorator]), boolean checkboxes ([Checkbox]), choice pickers,
/// date pickers ([material.showDatePicker]), group panel chips ([InputChip]),
/// and scrollbars ([Scrollbar] and [ScrollbarTheme]).
///
/// Core table widgets depend only on `package:flutter/widgets.dart`. Material
/// applications install these slots for an entire app or subtree using
/// [MzMaterialTableTheme]:
///
/// ```dart
/// MaterialApp(
///   builder: MzMaterialTableTheme.builder,
///   home: const OrdersPage(),
/// )
/// ```
///
/// Individual static methods can also be called directly from custom
/// [MzTableSlots] builders that override only selected cases.
///
/// See also:
///
///  * [MzMaterialTableTheme], which installs these slots and bridges Material
///    [ThemeData] into [MzTableTheme].
///  * [MzTableSlots], the inherited widget that holds table UI builders.
abstract final class MzMaterialTableSlots {
  /// Builds the column menu as a Material popup menu panel styled from the
  /// ambient [PopupMenuTheme].
  ///
  /// Renders each item in [details] separated by dividers between sections.
  /// Focuses the first enabled entry automatically and supports Up/Down arrow
  /// navigation.
  static Widget columnMenu(BuildContext context, MzColumnMenuDetails details) =>
      MzMaterialMenuPanel(
        sections: [
          for (final s in details.sections)
            [
              for (final i in s)
                (
                  label: i.label,
                  enabled: i.enabled,
                  onChosen: () => details.choose(i),
                ),
            ],
        ],
      );

  /// Shows the column menu's value checklist ([MzColumnMenu.checklist]) in a
  /// Material dialog on the nearest [Navigator].
  ///
  /// Displays a search field over distinct values with counts, "(Select all)",
  /// and "(Blanks)", or falls back to a "contains" text field when there are
  /// too many values to list.
  static Future<void> showFilterDialog(
    BuildContext context,
    MzColumnFilterDetails details,
  ) => mzShowMaterialFilterDialog(context, details);

  /// Shows a Material filter dialog for [field] on the nearest [Navigator]
  /// when no value checklist is used.
  ///
  /// Presents the column's filter input box together with Clear and Apply
  /// actions.
  static Future<void> showFilterBox(
    BuildContext context,
    MzColumnFilterField field,
  ) => mzShowMaterialFilterBox(context, field);

  /// Builds a Material-styled typed filter box (text, number, or date) from
  /// [details].
  ///
  /// Renders a dense borderless [InputDecoration] with the localized hint, an
  /// error indicator for unparseable text, and a date range picker trigger for
  /// date columns.
  static Widget filterBox(BuildContext context, MzFilterBoxDetails details) =>
      mzMaterialFilterBox(context, details);

  /// Builds the column menu's column chooser ([MzColumnMenu.columnChooser]) as
  /// a Material dialog listing a visibility checkbox per column and a Done
  /// action.
  static Widget columnChooser(
    BuildContext context,
    MzColumnPanelDetails details,
  ) => mzMaterialColumnChooser(context, details);

  /// Builds the columns management panel ([MzColumnPanel]) as a Material
  /// reorderable list with visibility checkboxes, pin menus, group-by toggles,
  /// and drag handles.
  static Widget columnPanel(
    BuildContext context,
    MzColumnPanelDetails details,
  ) => MzMaterialColumnPanel(details: details);

  /// Shows the side sheet opened by [showMzColumnPanel] on the nearest
  /// [Navigator].
  ///
  /// Slides in from the trailing edge over a modal barrier and dismisses on
  /// barrier tap, Escape, or the content's close callback.
  static Future<void> showSideSheet(
    BuildContext context,
    MzSideSheetDetails details,
  ) => mzShowMaterialSideSheet(context, details);

  /// Builds a choice cell editor's dropdown list as a Material popup menu
  /// panel displaying [details].
  ///
  /// Focuses [MzChoicePickerDetails.current] (or the first option when `null`)
  /// and supports arrow-key navigation.
  static Widget choicePicker(
    BuildContext context,
    MzChoicePickerDetails details,
  ) {
    if (details.labels.length > _MzMaterialChoiceList.virtualizeThreshold) {
      return _MzMaterialChoiceList(details: details);
    }
    return MzMaterialMenuPanel(
      focused: details.current ?? 0,
      sections: [
        [
          for (final (i, label) in details.labels.indexed)
            (label: label, enabled: true, onChosen: () => details.onPicked(i)),
        ],
      ],
    );
  }

  /// Builds a group panel chip ([MzGroupChip]) as a Material [InputChip] with
  /// a delete action.
  static Widget groupChip(BuildContext context, MzGroupChipDetails details) =>
      mzMaterialGroupChip(context, details);

  /// Builds a cell tooltip bubble styled from the ambient [TooltipTheme] and
  /// [Theme].
  static Widget tooltip(BuildContext context, String message) {
    final theme = Theme.of(context);
    final t = TooltipTheme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final desktop = switch (theme.platform) {
      .macOS || .linux || .windows => true,
      _ => false,
    };
    return ConstrainedBox(
      constraints:
          t.constraints ?? BoxConstraints(minHeight: desktop ? 24 : 32),
      child: Container(
        decoration:
            t.decoration ??
            BoxDecoration(
              color: (dark ? Colors.white : Colors.grey[700]!).withValues(
                alpha: 0.9,
              ),
              borderRadius: const BorderRadius.all(Radius.circular(4)),
            ),
        padding:
            t.padding ??
            EdgeInsets.symmetric(horizontal: desktop ? 8 : 16, vertical: 4),
        margin: t.margin,
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            message,
            textAlign: t.textAlign,
            style:
                t.textStyle ??
                theme.textTheme.bodyMedium?.copyWith(
                  color: dark ? Colors.black : Colors.white,
                  fontSize: desktop ? 12 : 14,
                ),
          ),
        ),
      ),
    );
  }

  /// Builds a cell editor's framing box as an [InputDecorator] configured from
  /// [MzCellEditorBoxDetails.style] (or dense and borderless when `null`).
  static Widget editorBox(
    BuildContext context,
    MzCellEditorBoxDetails details,
  ) => mzMaterialEditorBox(context, details);

  /// Builds Material filter row inputs for set and boolean columns
  /// ([MzTableFiltering.inputBuilder]).
  ///
  /// Returns a checklist menu for set columns, an any/yes/no dropdown for
  /// boolean columns, and `null` for all other column kinds so the table's
  /// built-in typed filter box is used.
  ///
  /// ```dart
  /// MzTableFiltering(
  ///   inputs: inputs,
  ///   onChanged: onFilterChanged,
  ///   inputBuilder: MzMaterialTableSlots.filterInput,
  /// )
  /// ```
  static Widget? filterInput(BuildContext context, MzColumnFilterField field) =>
      mzMaterialFilterInput(field);

  /// Builds a Material [Checkbox] for boolean cell editors displaying [value].
  static Widget checkbox(
    BuildContext context,
    // Matches MzCheckboxBuilder.
    // ignore: avoid_positional_boolean_parameters
    bool value,
    ValueChanged<bool?>? onChanged,
  ) => mzMaterialCheckbox(context, value, onChanged);

  /// Wraps [child] in an [MzTableSlots.merge] that installs Material editor
  /// boxes ([editorBox]) customized by [decorationBuilder].
  ///
  /// Preserves all other slots already in scope.
  ///
  /// ```dart
  /// MzMaterialTableSlots.decoratedEditors(
  ///   decorationBuilder: (context, kind, decoration) =>
  ///       kind == MzCellEditorKind.date
  ///       ? decoration.copyWith(suffixIcon: const Icon(Icons.event))
  ///       : decoration,
  ///   child: table,
  /// )
  /// ```
  static Widget decoratedEditors({
    required MzCellEditorDecorationBuilder decorationBuilder,
    required Widget child,
  }) => MzTableSlots.merge(
    editorBoxBuilder: (context, details) =>
        mzMaterialEditorBox(context, details, decorationBuilder),
    child: child,
  );

  /// Builds a Material [Scrollbar] for [details] layered over the ambient
  /// [ScrollbarTheme].
  ///
  /// Applies [MzScrollbarDetails.style] only to the table scrollbar while
  /// restoring the ambient [ScrollbarTheme] and [MediaQuery] for
  /// [MzScrollbarDetails.child].
  static Widget scrollbar(BuildContext context, MzScrollbarDetails details) {
    final app = ScrollbarTheme.of(context);
    final s = details.style;
    var child = details.child;
    final media = MediaQuery.maybeOf(context);
    if (details.padding != null && media != null) {
      child = MediaQuery(data: media, child: child);
    }
    if (s != null) child = ScrollbarTheme(data: app, child: child);
    final thumb = details.thumbVisibility;
    final styleThumb = s?.thumbVisibility;
    final thumbOff =
        thumb == false ||
        (thumb == null &&
            (styleThumb ?? app.thumbVisibility)?.resolve(const {}) == false);
    final appTrackOn =
        s == null && (app.trackVisibility?.resolve(const {}) ?? false);
    final track = thumbOff
        ? (appTrackOn ? false : null)
        : details.trackVisibility;
    Widget bar = Scrollbar(
      controller: details.controller,
      thumbVisibility: thumb,
      trackVisibility: track,
      thickness: details.thickness,
      notificationPredicate: details.notificationPredicate,
      scrollbarOrientation: details.axis == Axis.horizontal
          ? ScrollbarOrientation.bottom
          : null,
      child: child,
    );
    if (s != null) {
      final styleTrack = switch ((thumb, styleThumb, s.trackVisibility)) {
        (false, _, _) =>
          app.trackVisibility != null
              ? const WidgetStatePropertyAll<bool?>(false)
              : null,
        (true, _, final tr) => tr,
        (null, final st?, final tr) => switch (tr ?? app.trackVisibility) {
          final effTrack? => WidgetStateProperty.resolveWith<bool?>(
            (states) =>
                st.resolve(states) == false ? null : effTrack.resolve(states),
          ),
          null => null,
        },
        (null, null, final tr?) => switch (app.thumbVisibility) {
          final appThumb? => WidgetStateProperty.resolveWith<bool?>(
            (states) =>
                appThumb.resolve(states) == false ? null : tr.resolve(states),
          ),
          null => tr,
        },
        (null, null, null) => null,
      };
      bar = ScrollbarTheme(
        data: app.copyWith(
          thumbVisibility: styleThumb,
          thickness: s.thickness,
          trackVisibility: styleTrack,
          radius: s.radius,
          thumbColor: s.thumbColor,
          trackColor: s.trackColor,
          trackBorderColor: s.trackBorderColor,
          crossAxisMargin: s.crossAxisMargin,
          mainAxisMargin: s.mainAxisMargin,
          minThumbLength: s.minThumbLength,
          interactive: s.interactive,
        ),
        child: bar,
      );
    }
    if (details.padding case final p? when media != null) {
      bar = MediaQuery(
        data: media.copyWith(padding: p),
        child: bar,
      );
    }
    return bar;
  }

  /// Shows Material's date picker dialog ([material.showDatePicker]) on the
  /// nearest [Navigator] (`useRootNavigator: false`) using the bounds in
  /// [details].
  static Future<DateTime?> showDatePicker(
    BuildContext context,
    MzDatePickerDetails details,
  ) => material.showDatePicker(
    context: context,
    useRootNavigator: false,
    initialDate: details.initialDate,
    firstDate: details.firstDate,
    lastDate: details.lastDate,
  );
}

/// Arrow-key focus traversal shortcuts installed inside Material menus so Up
/// and Down arrows move focus between entries rather than scrolling the page.
@internal
const kMzMenuArrowShortcuts = <ShortcutActivator, Intent>{
  SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(
    TraversalDirection.up,
  ),
  SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(
    TraversalDirection.down,
  ),
};

/// A single menu item record rendered inside an [MzMaterialMenuPanel].
@internal
typedef MzMaterialMenuEntry = ({
  String label,
  bool enabled,
  VoidCallback onChosen,
});

/// Material popup menu panel rendered inside a table's menu anchor without
/// pushing a modal route.
///
/// Styled from the ambient [PopupMenuTheme] (Material 3 or Material 2
/// defaults) with a [PopupMenuDivider] between non-empty [sections]. Animates
/// width, height, and staggered per-entry opacity from the top-end corner
/// using [animation].
@internal
class MzMaterialMenuPanel extends StatelessWidget {
  /// Creates an [MzMaterialMenuPanel] displaying [sections].
  const MzMaterialMenuPanel({
    required this.sections,
    this.animation = kAlwaysCompleteAnimation,
    this.label,
    this.focused,
    super.key,
  });

  /// The groups of menu entries separated by [PopupMenuDivider] widgets.
  final List<List<MzMaterialMenuEntry>> sections;

  /// The open and close reveal animation for the panel.
  final Animation<double> animation;

  /// The semantic label announced for the menu container.
  final String? label;

  /// The zero-based flat entry index across [sections] that receives initial
  /// focus when opening, or `null` to focus the first enabled entry.
  final int? focused;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final popup = PopupMenuTheme.of(context);
    final m3 = theme.useMaterial3;
    final groups = [
      for (final s in sections)
        if (s.isNotEmpty) s,
    ];
    final entries = [for (final s in groups) ...s];
    final first = switch (focused) {
      final i? when i >= 0 && i < entries.length && entries[i].enabled => i,
      _ => entries.indexWhere((item) => item.enabled),
    };
    var at = 0;
    final children = <Widget>[
      for (final (index, section) in groups.indexed) ...[
        if (index > 0) const PopupMenuDivider(),
        for (final item in section)
          _MzMaterialMenuEntry(item: item, autofocus: at++ == first),
      ],
    ];
    final unit = 1 / (children.length + 1.5);
    final width = Interval(0, unit);
    final height = Interval(0, unit * children.length);
    return Shortcuts(
      shortcuts: kMzMenuArrowShortcuts,
      child: FocusScope(
        child: Material(
          type: MaterialType.card,
          shape:
              popup.shape ??
              (m3
                  ? const RoundedRectangleBorder(
                      borderRadius: BorderRadius.all(Radius.circular(4)),
                    )
                  : null),
          color:
              popup.color ?? (m3 ? theme.colorScheme.surfaceContainer : null),
          elevation: popup.elevation ?? (m3 ? 3 : 8),
          shadowColor:
              popup.shadowColor ?? (m3 ? theme.colorScheme.shadow : null),
          surfaceTintColor:
              popup.surfaceTintColor ?? (m3 ? Colors.transparent : null),
          child: AnimatedBuilder(
            animation: animation,
            builder: (context, child) {
              final t = animation.value.clamp(0.0, 1.0);
              return Align(
                alignment: AlignmentDirectional.topEnd,
                widthFactor: width.transform(t),
                heightFactor: height.transform(t),
                child: child,
              );
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 112, maxWidth: 280),
              child: IntrinsicWidth(
                stepWidth: 56,
                child: Semantics(
                  role: SemanticsRole.menu,
                  explicitChildNodes: true,
                  label: label,
                  child: SingleChildScrollView(
                    primary: false,
                    padding:
                        popup.menuPadding ??
                        const EdgeInsets.symmetric(vertical: 8),
                    child: ListBody(
                      children: [
                        for (final (i, child) in children.indexed)
                          FadeTransition(
                            opacity: animation.drive(
                              _MzClampedInterval(
                                (i + 1) * unit,
                                math.min((i + 2.5) * unit, 1),
                              ),
                            ),
                            child: child,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Virtualized Material choice list for large option lists (> 24 options) so
// opening a choice editor with thousands of options builds only visible rows.
class _MzMaterialChoiceList extends StatefulWidget {
  const _MzMaterialChoiceList({required this.details});

  final MzChoicePickerDetails details;

  static const int virtualizeThreshold = 24;
  static const double _itemExtent = 36;
  static const double _maxHeight = 320;
  static const double _width = 224;

  @override
  State<_MzMaterialChoiceList> createState() => _MzMaterialChoiceListState();
}

class _MzMaterialChoiceListState extends State<_MzMaterialChoiceList> {
  late final ScrollController _scroll;

  @override
  void initState() {
    super.initState();
    final current = widget.details.current ?? 0;
    _scroll = ScrollController(
      initialScrollOffset: math.max(
        0,
        current * _MzMaterialChoiceList._itemExtent -
            _MzMaterialChoiceList._itemExtent,
      ),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final popup = PopupMenuTheme.of(context);
    final m3 = theme.useMaterial3;
    final details = widget.details;
    final count = details.labels.length;
    final first = switch (details.current) {
      final i? when i >= 0 && i < count => i,
      _ => 0,
    };
    final padding =
        popup.menuPadding ?? const EdgeInsets.symmetric(vertical: 8);
    final height = math.min<double>(
      _MzMaterialChoiceList._maxHeight,
      count * _MzMaterialChoiceList._itemExtent + padding.vertical,
    );
    return Shortcuts(
      shortcuts: kMzMenuArrowShortcuts,
      child: FocusScope(
        child: Material(
          type: MaterialType.card,
          shape:
              popup.shape ??
              (m3
                  ? const RoundedRectangleBorder(
                      borderRadius: BorderRadius.all(Radius.circular(4)),
                    )
                  : null),
          color:
              popup.color ?? (m3 ? theme.colorScheme.surfaceContainer : null),
          elevation: popup.elevation ?? (m3 ? 3 : 8),
          shadowColor:
              popup.shadowColor ?? (m3 ? theme.colorScheme.shadow : null),
          surfaceTintColor:
              popup.surfaceTintColor ?? (m3 ? Colors.transparent : null),
          child: Semantics(
            role: SemanticsRole.menu,
            explicitChildNodes: true,
            child: SizedBox(
              width: _MzMaterialChoiceList._width,
              height: height,
              child: ListView.builder(
                primary: false,
                controller: _scroll,
                padding: padding,
                itemCount: count,
                itemExtent: _MzMaterialChoiceList._itemExtent,
                itemBuilder: (_, i) => _MzMaterialMenuEntry(
                  item: (
                    label: details.labels[i],
                    enabled: true,
                    onChosen: () => details.onPicked(i),
                  ),
                  autofocus: i == first,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// A single entry row in MzMaterialMenuPanel (minimum height 36, styled from
// PopupMenuTheme) activated by tap, Enter, or Space.
class _MzMaterialMenuEntry extends StatelessWidget {
  const _MzMaterialMenuEntry({required this.item, required this.autofocus});

  final MzMaterialMenuEntry item;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final popup = PopupMenuTheme.of(context);
    final style =
        popup.labelTextStyle?.resolve({
          if (!item.enabled) WidgetState.disabled,
        }) ??
        popup.textStyle ??
        theme.textTheme.labelLarge;
    return Semantics(
      role: SemanticsRole.menuItem,
      child: InkWell(
        autofocus: autofocus,
        onTap: item.enabled ? item.onChosen : null,
        canRequestFocus: item.enabled,
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          alignment: AlignmentDirectional.centerStart,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            item.label,
            // An English "Filter…" in a right-to-left table keeps its
            // ellipsis at its end.
            textDirection: mzTextDirectionOf(item.label),
            style: item.enabled
                ? style
                : style?.copyWith(color: theme.disabledColor),
          ),
        ),
      ),
    );
  }
}

/// Signature for a builder that customizes the [InputDecoration] produced for
/// a Material cell editor of [kind].
///
/// Used by [MzMaterialTableSlots.decoratedEditors] to add properties such as
/// prefix or suffix icons to [decoration].
typedef MzCellEditorDecorationBuilder = InputDecoration Function(
  BuildContext context,
  MzCellEditorKind kind,
  InputDecoration decoration,
);

// Dense, borderless decoration used when an editor has no MzCellEditorStyle.
const InputDecoration _dense = InputDecoration(
  isDense: true,
  border: InputBorder.none,
  contentPadding: EdgeInsets.symmetric(horizontal: 8),
);

// Converts a ShapeBorder to an equivalent InputBorder when possible.
InputBorder? _input(ShapeBorder? shape, TextDirection direction) =>
    switch (shape) {
      null => null,
      final InputBorder border => border,
      final RoundedRectangleBorder box => OutlineInputBorder(
        borderRadius: box.borderRadius.resolve(direction),
        borderSide: box.side,
      ),
      final OutlinedBorder other => OutlineInputBorder(borderSide: other.side),
      _ => null,
    };

/// Builds the [InputDecoration] for a Material cell editor of [kind] using
/// [style], substituting the error border when [error] is `true` and passing
/// the result through [builder] if non-null.
@internal
InputDecoration mzMaterialEditorDecoration(
  BuildContext context,
  MzCellEditorKind kind,
  MzCellEditorStyle? style, {
  bool error = false,
  MzCellEditorDecorationBuilder? builder,
}) {
  var decoration = _dense;
  if (style != null) {
    final dir = Directionality.maybeOf(context) ?? TextDirection.ltr;
    final err = error ? _input(style.errorBorder, dir) : null;
    decoration = decoration.copyWith(
      contentPadding: style.contentPadding,
      border: err ?? _input(style.border, dir),
      enabledBorder: err ?? _input(style.enabledBorder, dir),
      focusedBorder: err ?? _input(style.focusedBorder, dir),
      filled: style.fillColor == null ? null : true,
      fillColor: style.fillColor,
    );
  }
  return builder?.call(context, kind, decoration) ?? decoration;
}

/// Builds the Material editor framing box for [details], optionally applying
/// [builder] to the resolved [InputDecoration].
@internal
Widget mzMaterialEditorBox(
  BuildContext context,
  MzCellEditorBoxDetails details, [
  MzCellEditorDecorationBuilder? builder,
]) {
  final style = details.style;
  if (style == null && builder == null) {
    switch (details.kind) {
      case MzCellEditorKind.checkbox:
        return details.child;
      case MzCellEditorKind.date || MzCellEditorKind.choice:
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: details.child,
          ),
        );
      case _:
    }
  }
  var decoration = mzMaterialEditorDecoration(
    context,
    details.kind,
    style,
    error: details.error,
    builder: builder,
  );
  if (decoration.contentPadding != null &&
      decoration.label == null &&
      decoration.labelText == null &&
      decoration.helper == null &&
      decoration.helperText == null &&
      decoration.error == null &&
      decoration.errorText == null) {
    final p = decoration.contentPadding!.resolve(
      Directionality.maybeOf(context) ?? TextDirection.ltr,
    );
    if (p.vertical > 0) {
      decoration = decoration.copyWith(
        contentPadding: EdgeInsets.only(left: p.left, right: p.right),
      );
    }
  }
  return InputDecorator(
    decoration: decoration,
    expands: true,
    textAlignVertical: TextAlignVertical.center,
    isFocused: details.focused,
    isEmpty: details.empty,
    baseStyle: DefaultTextStyle.of(context).style.merge(style?.textStyle),
    child: details.child,
  );
}

/// Builds a non-focus-traversable Material [Checkbox] displaying [value] for
/// boolean cell editors.
@internal
Widget mzMaterialCheckbox(
  BuildContext context,
  // Matches MzCheckboxBuilder.
  // ignore: avoid_positional_boolean_parameters
  bool value,
  ValueChanged<bool?>? onChanged,
) => Center(
  child: ExcludeFocus(
    child: Checkbox(value: value, onChanged: onChanged ?? (_) {}),
  ),
);

final _fromMaterial = Expando<MzTableTokens>('MzTableTokens');

/// Derives an [MzTableColors] palette from a Material [ColorScheme].
///
/// Maps [ColorScheme.surfaceContainerHighest] to
/// [MzTableColors.surfaceVariant] and [ColorScheme.outlineVariant] to
/// [MzTableColors.outline]. Because [ColorScheme] has no dedicated success or
/// warning roles, [success] and [warning] can be supplied explicitly; when
/// omitted they default to [MzTableColors.neutral] or
/// [MzTableColors.neutralDark] according to [ColorScheme.brightness].
MzTableColors mzTableColorsFromColorScheme(
  ColorScheme scheme, {
  Color? success,
  Color? warning,
}) {
  final dark = scheme.brightness == Brightness.dark;
  return MzTableColors(
    primary: scheme.primary,
    onPrimary: scheme.onPrimary,
    surface: scheme.surface,
    onSurface: scheme.onSurface,
    surfaceVariant: scheme.surfaceContainerHighest,
    outline: scheme.outlineVariant,
    error: scheme.error,
    success:
        success ??
        (dark ? MzTableColors.neutralDark : MzTableColors.neutral).success,
    warning:
        warning ??
        (dark ? MzTableColors.neutralDark : MzTableColors.neutral).warning,
    shadow: scheme.shadow,
  );
}

/// Derives an [MzTableTypography] from a Material [TextTheme], mapping
/// [TextTheme.bodyMedium] to [MzTableTypography.body], [TextTheme.labelLarge]
/// to [MzTableTypography.label], and [TextTheme.bodySmall] to
/// [MzTableTypography.caption].
MzTableTypography mzTableTypographyFromTextTheme(TextTheme theme) =>
    MzTableTypography(
      body: theme.bodyMedium,
      label: theme.labelLarge,
      caption: theme.bodySmall,
    );

/// Derives an [MzTableTokens] from a Material [ThemeData], caching the result
/// per [ThemeData] instance.
///
/// Maps [ThemeData.colorScheme] via [mzTableColorsFromColorScheme],
/// [ThemeData.textTheme] via [mzTableTypographyFromTextTheme], and
/// [VisualDensity.vertical] to [MzTableDensity.compact] (negative),
/// [MzTableDensity.comfortable] (positive), or [MzTableDensity.standard]
/// (zero).
MzTableTokens mzTableTokensFromMaterial(ThemeData theme) =>
    _fromMaterial[theme] ??= MzTableTokens(
      colors: mzTableColorsFromColorScheme(theme.colorScheme),
      typography: mzTableTypographyFromTextTheme(theme.textTheme),
      density: switch (theme.visualDensity.vertical) {
        < 0 => MzTableDensity.compact,
        > 0 => MzTableDensity.comfortable,
        _ => MzTableDensity.standard,
      },
    );

/// A [ThemeExtension] from `package:material_ui/material_ui.dart` that stores
/// an [MzTableThemeData] inside [ThemeData.extensions].
///
/// This extension targets `package:material_ui/material_ui.dart`'s [ThemeData]
/// (not `package:flutter/material.dart`). Storing table theme overrides in
/// [ThemeData.extensions] allows them to switch and interpolate automatically
/// alongside light and dark Material themes. [MzMaterialTableTheme] reads this
/// extension and exposes its [data] to descendant tables through
/// [MzTableTheme].
///
/// ```dart
/// MaterialApp(
///   theme: ThemeData(
///     extensions: const [
///       MzTableThemeExtension(MzTableThemeData(dataRowHeight: 40)),
///     ],
///   ),
///   builder: MzMaterialTableTheme.builder,
///   home: const OrdersPage(),
/// )
/// ```
///
/// See also:
///
///  * [MzMaterialTableTheme], which reads this extension and applies it to
///    descendant tables.
///  * [MzTableThemeData], the wrapped table styling configuration.
@immutable
class MzTableThemeExtension extends ThemeExtension<MzTableThemeExtension> {
  /// Creates an [MzTableThemeExtension] holding [data].
  const MzTableThemeExtension(this.data);

  /// The table theme overrides stored in the Material [ThemeData].
  final MzTableThemeData data;

  @override
  MzTableThemeExtension copyWith({MzTableThemeData? data}) =>
      MzTableThemeExtension(data ?? this.data);

  @override
  MzTableThemeExtension lerp(MzTableThemeExtension? other, double t) =>
      other == null ? this : MzTableThemeExtension(data.lerp(other.data, t));

  @override
  bool operator ==(Object other) =>
      other is MzTableThemeExtension && other.data == data;

  @override
  int get hashCode => data.hashCode;
}

/// Bridges Material's [Theme] into [MzTableTheme] and [MzTableSlots] for
/// descendant [MzTable] and [MzSliverTable] widgets.
///
/// Installs [MzMaterialTableSlots] beneath any slots already provided by an
/// enclosing [MzTableSlots] (preserving custom slot overrides, and passing
/// [MzTableSlots.swipeActionsBuilder] through unchanged). Also merges the
/// ambient [MzTableThemeExtension] beneath any enclosing [MzTableTheme],
/// deriving [MzTableTokens] via [mzTableTokensFromMaterial] when neither theme
/// supplies tokens.
///
/// ```dart
/// MaterialApp(
///   builder: MzMaterialTableTheme.builder,
///   home: const OrdersPage(),
/// )
/// ```
///
/// See also:
///
///  * [MzMaterialTableSlots], the Material slot implementations installed by
///    this widget.
///  * [MzTableThemeExtension], which carries table theme overrides inside
///    [ThemeData.extensions].
///  * [MzTableTheme], the core inherited theme populated by this widget.
class MzMaterialTableTheme extends StatelessWidget {
  /// Creates an [MzMaterialTableTheme] that supplies Material table styling
  /// and slots to [child].
  const MzMaterialTableTheme({required this.child, super.key});

  /// Wraps [child] in an [MzMaterialTableTheme], matching the signature of
  /// [MaterialApp.builder] so every route, dialog, and menu inherits Material
  /// table styling.
  ///
  /// Renders [SizedBox.shrink] if [child] is `null`.
  static Widget builder(BuildContext context, Widget? child) =>
      MzMaterialTableTheme(child: child ?? const SizedBox.shrink());

  /// The widget subtree receiving Material table theme and slot defaults.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final extension = theme.extension<MzTableThemeExtension>();
    final outer = MzTableTheme.maybeOf(context);
    final s = MzTableSlots.maybeOf(context);
    final Widget result = MzTableSlots(
      columnMenuBuilder:
          s?.columnMenuBuilder ?? MzMaterialTableSlots.columnMenu,
      tooltipBuilder: s?.tooltipBuilder ?? MzMaterialTableSlots.tooltip,
      swipeActionsBuilder: s?.swipeActionsBuilder,
      showDatePicker: s?.showDatePicker ?? MzMaterialTableSlots.showDatePicker,
      editorBoxBuilder: s?.editorBoxBuilder ?? MzMaterialTableSlots.editorBox,
      checkboxBuilder: s?.checkboxBuilder ?? MzMaterialTableSlots.checkbox,
      scrollbarBuilder: s?.scrollbarBuilder ?? MzMaterialTableSlots.scrollbar,
      showFilterDialog:
          s?.showFilterDialog ?? MzMaterialTableSlots.showFilterDialog,
      showFilterBox: s?.showFilterBox ?? MzMaterialTableSlots.showFilterBox,
      filterBoxBuilder: s?.filterBoxBuilder ?? MzMaterialTableSlots.filterBox,
      filterInputBuilder:
          s?.filterInputBuilder ?? MzMaterialTableSlots.filterInput,
      columnChooserBuilder:
          s?.columnChooserBuilder ?? MzMaterialTableSlots.columnChooser,
      columnPanelBuilder:
          s?.columnPanelBuilder ?? MzMaterialTableSlots.columnPanel,
      showSideSheet: s?.showSideSheet ?? MzMaterialTableSlots.showSideSheet,
      choicePickerBuilder:
          s?.choicePickerBuilder ?? MzMaterialTableSlots.choicePicker,
      groupChipBuilder: s?.groupChipBuilder ?? MzMaterialTableSlots.groupChip,
      child: child,
    );
    final merged = switch ((extension?.data, outer)) {
      (null, final o) => o,
      (final e?, null) => e,
      (final e?, final o?) => e.merge(o),
    };
    final tokens = merged?.tokens ?? mzTableTokensFromMaterial(theme);
    final data = (merged ?? const MzTableThemeData()).copyWith(tokens: tokens);
    return MzTableTheme(data: data, child: result);
  }
}

/// Converts a Material [InputDecoration] (resolved against the ambient
/// [ThemeData.inputDecorationTheme]) into a canvas-painted [MzCellStyle] for
/// [MzTableCellThemeData.editableCellStyle].
///
/// Maps [OutlineInputBorder], [UnderlineInputBorder], [InputBorder.none],
/// [InputDecoration.enabledBorder], [InputDecoration.focusedBorder] (applied
/// to both [WidgetState.focused] and [WidgetState.hovered]),
/// [InputDecoration.disabledBorder], [InputDecoration.filled],
/// [InputDecoration.fillColor], [InputDecoration.hoverColor],
/// [InputDecoration.contentPadding], and [SystemMouseCursors.text] without
/// mounting per-cell widgets until editing begins. When [decoration] is `null`,
/// `const InputDecoration()` is resolved against the ambient input theme.
MzCellStyle mzCellStyleFromInputDecoration(
  BuildContext context, {
  InputDecoration? decoration,
}) {
  final theme = Theme.of(context);
  final effective = (decoration ?? const InputDecoration()).applyDefaults(
    theme.inputDecorationTheme,
  );
  final filled = effective.filled ?? false;
  final fill = filled
      ? (WidgetStateProperty.resolveAs(
              effective.fillColor,
              const <WidgetState>{},
            ) ??
            theme.colorScheme.surfaceContainerHighest)
      : null;
  final disabledFill = filled
      ? WidgetStateProperty.resolveAs(effective.fillColor, const <WidgetState>{
          WidgetState.disabled,
        })
      : null;
  final rawHover = WidgetStateProperty.resolveAs(
    effective.hoverColor,
    const <WidgetState>{WidgetState.hovered},
  );
  final hoverFill = fill != null
      ? Color.alphaBlend(rawHover ?? theme.hoverColor, fill)
      : rawHover;

  BoxBorder? toBoxBorder(InputBorder border, Color fallbackColor) {
    if (border == InputBorder.none) return null;
    final side = border.borderSide == BorderSide.none
        ? BorderSide(color: fallbackColor)
        : border.borderSide;
    return border is UnderlineInputBorder
        ? Border(bottom: side)
        : Border.fromBorderSide(side);
  }

  final enabledInput =
      effective.enabledBorder ??
      effective.border ??
      const UnderlineInputBorder();
  final enabledBox = toBoxBorder(enabledInput, theme.colorScheme.outline);
  final focusedBox = effective.focusedBorder == null
      ? null
      : toBoxBorder(effective.focusedBorder!, theme.colorScheme.primary);
  final disabledBox = effective.disabledBorder == null
      ? null
      : toBoxBorder(effective.disabledBorder!, theme.disabledColor);
  final borderRadius = switch (enabledInput) {
    OutlineInputBorder(:final borderRadius) => borderRadius,
    UnderlineInputBorder(:final borderRadius) => borderRadius,
    _ => null,
  };

  return MzCellStyle(
    background: fill == null && hoverFill == null && disabledFill == null
        ? null
        : WidgetStateProperty<Color?>.fromMap({
            if (disabledFill != null) WidgetState.disabled: disabledFill,
            if (hoverFill != null) WidgetState.hovered: hoverFill,
            WidgetState.any: fill,
          }),
    border: enabledBox == null && focusedBox == null && disabledBox == null
        ? null
        : WidgetStateProperty<BoxBorder?>.fromMap({
            if (disabledBox != null) WidgetState.disabled: disabledBox,
            if (focusedBox != null) WidgetState.focused: focusedBox,
            if (focusedBox != null) WidgetState.hovered: focusedBox,
            if (enabledBox != null) WidgetState.any: enabledBox,
          }),
    borderRadius: borderRadius,
    padding: effective.contentPadding,
    cursor: const WidgetStatePropertyAll<MouseCursor>(SystemMouseCursors.text),
  );
}

class _MzClampedInterval extends Animatable<double> {
  const _MzClampedInterval(this.begin, this.end);

  final double begin;
  final double end;

  @override
  double transform(double t) => Interval(begin, end).transform(t.clamp(0, 1));
}
