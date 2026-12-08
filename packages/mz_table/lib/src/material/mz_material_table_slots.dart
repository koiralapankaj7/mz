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

/// The Material looks of a table's built-in UI, for the slots of
/// [MzTableSlots]: the column menu as a Material menu panel, the tooltip
/// bubble of the ambient [TooltipTheme], Material's date picker, the cell
/// editors' boxes as [InputDecorator]s, Material's [Checkbox] and
/// Material's [Scrollbar].
///
/// The table itself is built with `package:flutter/widgets.dart` alone; a
/// Material app installs these looks with `MzMaterialTableTheme`, for the
/// whole app or around the table:
///
/// ```dart
/// MaterialApp(
///   builder: MzMaterialTableTheme.builder,
///   home: const OrdersPage(),
/// )
/// ```
///
/// Each one is also here to call from a slot of the app's own that
/// replaces only some cases.
abstract final class MzMaterialTableSlots {
  /// The column menu: a Material menu panel (from the ambient
  /// [PopupMenuTheme]) with an entry per item and a divider between
  /// sections; the first enabled entry takes the focus and the arrows move
  /// it.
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

  /// The column menu's "Filter…" value checklist (`MzColumnMenu.checklist`)
  /// on the nearest navigator: a Material dialog with a search box over
  /// the values with their counts, "(Select all)" and "(Blanks)"; a
  /// "contains" field when there are too many values to list.
  static Future<void> showFilterDialog(
    BuildContext context,
    MzColumnFilterDetails details,
  ) => mzShowMaterialFilterDialog(context, details);

  /// The column menu's "Filter…" dialog without a checklist, on the
  /// nearest navigator: the column's box (a dense text field, the set or
  /// boolean box) in a Material dialog with Clear and Apply.
  static Future<void> showFilterBox(
    BuildContext context,
    MzColumnFilterField field,
  ) => mzShowMaterialFilterBox(context, field);

  /// The typed filter boxes' look (text, number, date): a dense,
  /// borderless input decoration with the hint, an error icon for text
  /// the app cannot read and a date range picker for a date box.
  static Widget filterBox(BuildContext context, MzFilterBoxDetails details) =>
      mzMaterialFilterBox(context, details);

  /// The column menu's column chooser (`MzColumnMenu.columnChooser`): a
  /// Material dialog with a checkbox per column and Done.
  static Widget columnChooser(
    BuildContext context,
    MzColumnPanelDetails details,
  ) => mzMaterialColumnChooser(context, details);

  /// The columns panel (`MzColumnPanel`): a Material reorderable list with
  /// a visibility checkbox, a pin menu, a group-by toggle and a drag
  /// handle per column.
  static Widget columnPanel(
    BuildContext context,
    MzColumnPanelDetails details,
  ) => MzMaterialColumnPanel(details: details);

  /// The side sheet of `showMzColumnPanel`: a Material sheet sliding in at
  /// the end edge over a barrier, on the nearest navigator, closed by its
  /// content, the barrier or Escape.
  static Future<void> showSideSheet(
    BuildContext context,
    MzSideSheetDetails details,
  ) => mzShowMaterialSideSheet(context, details);

  /// A choice editor's list: a Material menu panel of the options, the
  /// current one (else the first) focused, the arrows moving it.
  static Widget choicePicker(
    BuildContext context,
    MzChoicePickerDetails details,
  ) => MzMaterialMenuPanel(
    focused: details.current ?? 0,
    sections: [
      [
        for (final (i, label) in details.labels.indexed)
          (label: label, enabled: true, onChosen: () => details.onPicked(i)),
      ],
    ],
  );

  /// A group panel's chip (`MzGroupChip`): a Material [InputChip] with a
  /// delete button.
  static Widget groupChip(BuildContext context, MzGroupChipDetails details) =>
      mzMaterialGroupChip(context, details);

  /// The cell tooltip bubble: Material's tooltip look, from the ambient
  /// [TooltipTheme].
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

  /// The box of every cell editor: an [InputDecorator] whose
  /// [InputDecoration] comes from the editor's `MzCellEditorStyle` (dense
  /// and borderless without one), as a [TextField] decorates its field.
  static Widget editorBox(
    BuildContext context,
    MzCellEditorBoxDetails details,
  ) => mzMaterialEditorBox(context, details);

  /// The filter row's Material boxes (`MzTableFiltering.inputBuilder`): a
  /// checklist menu of the column's values for a set column and an any /
  /// yes / no dropdown for a boolean one; null for the other kinds, which
  /// keep the table's own typed box.
  ///
  /// ```dart
  /// filtering: MzTableFiltering(
  ///   inputs: _inputs,
  ///   onChanged: _filter,
  ///   inputBuilder: MzMaterialTableSlots.filterInput,
  /// ),
  /// ```
  static Widget? filterInput(BuildContext context, MzColumnFilterField field) =>
      mzMaterialFilterInput(field);

  /// The yes / no editor's checkbox: a Material [Checkbox].
  static Widget checkbox(
    BuildContext context,
    // Matches MzCheckboxBuilder.
    // ignore: avoid_positional_boolean_parameters
    bool value,
    ValueChanged<bool?>? onChanged,
  ) => mzMaterialCheckbox(context, value, onChanged);

  /// [child] with the Material editor boxes ([editorBox]) where
  /// [decorationBuilder] has the last word on each editor's
  /// [InputDecoration], over the slots in scope:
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

  /// A table's scrollbar: Material's [Scrollbar] under the ambient
  /// [ScrollbarTheme], with the table's style (`MzTableScrollbars.style`)
  /// over it for the scrollbar alone (the content keeps the app's).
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

  /// The date editor's picker: Material's date picker dialog, on the
  /// nearest navigator.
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

/// The web's default shortcuts map Up and Down arrows to scrolling; inside
/// Material menus they move the focus between entries.
@internal
const kMzMenuArrowShortcuts = <ShortcutActivator, Intent>{
  SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(
    TraversalDirection.up,
  ),
  SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(
    TraversalDirection.down,
  ),
};

/// An entry of a Material menu panel ([MzMaterialMenuPanel]).
@internal
typedef MzMaterialMenuEntry = ({
  String label,
  bool enabled,
  VoidCallback onChosen,
});

/// What a Material popup menu shows, without its route (the table's menu
/// anchor places it): the ambient [PopupMenuTheme]'s panel (its Material 3,
/// else 2, defaults) with an entry per item and a divider between
/// sections; the first enabled entry takes the focus and the arrows move
/// it.
///
/// As [animation] runs (a popup menu's timing, from the table's menu
/// anchor) the panel grows from its top-end corner, to full width in the
/// first unit and to full height by the last entry's, and each entry fades
/// in over a unit and a half from its own start, as Flutter's popup menu
/// (material/popup_menu.dart) fades its entries in.
@internal
class MzMaterialMenuPanel extends StatelessWidget {
  /// The panel of [sections].
  const MzMaterialMenuPanel({
    required this.sections,
    this.animation = kAlwaysCompleteAnimation,
    this.label,
    this.focused,
    super.key,
  });

  /// The entries, in groups separated by dividers.
  final List<List<MzMaterialMenuEntry>> sections;

  /// The menu's open and close animation.
  final Animation<double> animation;

  /// The menu's semantics label (as `showMenu` names its menu).
  final String? label;

  /// The entry that takes the focus as the panel opens, counted over all
  /// [sections]; the first enabled one when null.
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

/// An entry of [MzMaterialMenuPanel]: a popup menu item's look (height
/// 36, the popup theme's label style), chosen by a tap, Enter or Space.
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

/// Builds the final [InputDecoration] of a Material cell editor from the
/// one its style made (`MzMaterialTableSlots.decoratedEditors`): a suffix
/// icon on date editors, a prefix on numbers, anything [InputDecoration]
/// offers.
typedef MzCellEditorDecorationBuilder = InputDecoration Function(
  BuildContext context,
  MzCellEditorKind kind,
  InputDecoration decoration,
);

/// The dense, borderless decoration of an editor without a style.
const InputDecoration _dense = InputDecoration(
  isDense: true,
  border: InputBorder.none,
  contentPadding: EdgeInsets.symmetric(horizontal: 8),
);

/// [shape] as an [InputBorder]: itself when it is one, an
/// [OutlineInputBorder] of a rounded rectangle's radius and side.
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

/// The [InputDecoration] of a [kind] editor in [style] (dense and
/// borderless without one); [error] swaps in its error border; then
/// [builder].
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

/// An editor's box: an [InputDecorator] decorated by its style, then
/// [builder], as a `TextField` decorates its `EditableText`. Without a
/// style a text or number editor is a dense, borderless field and the
/// others show their value plain (a checkbox as it is).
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
  return InputDecorator(
    decoration: mzMaterialEditorDecoration(
      context,
      details.kind,
      style,
      error: details.error,
      builder: builder,
    ),
    expands: true,
    textAlignVertical: TextAlignVertical.center,
    isFocused: details.focused,
    isEmpty: details.empty,
    baseStyle: DefaultTextStyle.of(context).style.merge(style?.textStyle),
    child: details.child,
  );
}

/// The yes / no editor's checkbox: a Material [Checkbox] (the editor takes
/// the keys and the focus; the checkbox stays out of the traversal).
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

/// Colours from a Material [ColorScheme]; [success] and [warning] (which
/// Material lacks) can be passed.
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

/// Typography from a Material [TextTheme] (`bodyMedium`, `labelLarge`,
/// `bodySmall`).
MzTableTypography mzTableTypographyFromTextTheme(TextTheme theme) =>
    MzTableTypography(
      body: theme.bodyMedium,
      label: theme.labelLarge,
      caption: theme.bodySmall,
    );

/// Design tokens derived from a Material [theme]: its colour scheme, text
/// theme and density. Cached per [ThemeData] instance.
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

/// A table theme kept in a Material [ThemeData.extensions], so that it
/// switches and animates with the app's light and dark themes.
///
/// [MzMaterialTableTheme] gives it to the tables below it.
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
@immutable
class MzTableThemeExtension extends ThemeExtension<MzTableThemeExtension> {
  /// Keeps [data] in a Material theme.
  const MzTableThemeExtension(this.data);

  /// The table theme.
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

/// Gives the tables in [child] Material's looks: the slots of
/// [MzMaterialTableSlots] under the [MzTableSlots] already in scope (an
/// app's own slot wins over a Material one), and the
/// [MzTableThemeExtension] of the ambient [Theme] under the [MzTableTheme]
/// already in scope.
///
/// Like Material's [Theme] for Cupertino widgets: the table itself reads
/// only [MzTableTheme] and [MzTableSlots], and this widget turns the
/// Material theme into them.
class MzMaterialTableTheme extends StatelessWidget {
  /// Gives the tables in [child] Material's looks.
  const MzMaterialTableTheme({required this.child, super.key});

  /// An app-wide [MzMaterialTableTheme], for `MaterialApp.builder`: the
  /// pages, dialogs and menus of the app all get it.
  static Widget builder(BuildContext context, Widget? child) =>
      MzMaterialTableTheme(child: child ?? const SizedBox.shrink());

  /// The subtree.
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

/// Converts a Material [InputDecoration] (resolved over
/// `Theme.of(context).inputDecorationTheme`) into a Canvas-painted
/// [MzCellStyle] for `MzTableCellThemeData.editableCellStyle`.
///
/// Maps [OutlineInputBorder] (with its border radius and side),
/// [UnderlineInputBorder] (bottom border side and top fill radius),
/// [InputBorder.none], `enabledBorder` / `focusedBorder` / `disabledBorder`,
/// `filled` / `fillColor`, `hoverColor`, `contentPadding`, and
/// [SystemMouseCursors.text] with zero per-cell widgets until editing starts.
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
