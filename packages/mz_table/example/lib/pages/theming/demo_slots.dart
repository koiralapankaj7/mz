import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

/// Every [MzTableSlots] entry, and the two parts of the 2.0 table that
/// the app builds itself, for the slots page's switches.
enum SlotKind {
  columnMenu('MzTableSlots.columnMenuBuilder', 'Column menu → icon card'),
  filterDialog('MzTableSlots.showFilterDialog', 'Filter dialog → value chips'),
  columnChooser(
    'MzTableSlots.columnChooserBuilder',
    'Column chooser → chip wall',
  ),
  checkbox('MzTableSlots.checkboxBuilder', 'Boolean editor → check pill'),
  choicePicker(
    'MzTableSlots.choicePickerBuilder',
    'Choice editor → option card',
  ),
  datePicker('MzTableSlots.showDatePicker', 'Date editor → calendar card'),
  tooltip('MzTableSlots.tooltipBuilder', 'Cell and header tooltip bubble'),
  contextMenu('MzTable.contextMenuBuilder', 'Row context menu'),
  filterInput('MzTableFiltering.inputBuilder', 'Filter-row text inputs'),
  columnPanel('MzTableSlots.columnPanelBuilder', 'Columns tool panel'),
  sideSheet('MzTableSlots.showSideSheet', 'Side sheet (from the start edge)'),
  groupChip('MzTableSlots.groupChipBuilder', 'Group panel chips'),
  swipeActions('MzTableSlots.swipeActionsBuilder', 'Swipe action strip');

  const SlotKind(this.api, this.label);

  /// Where the custom version goes.
  final String api;

  /// What the custom version is.
  final String label;
}

/// The gallery's replacements for the table's built-in UI: one static
/// method per [MzTableSlots] entry, each built only from its details
/// object and styled from the [MzTableTokens] tokens. Static tear-offs stay
/// equal between builds, so the theme does not notify needlessly.
abstract final class DemoSlots {
  /// [child] with the slots of the [enabled] kinds over the ones in scope
  /// (MzTableSlots.merge): the others stay Material.
  static Widget merge(Set<SlotKind> enabled, {required Widget child}) {
    bool on(SlotKind kind) => enabled.contains(kind);
    return MzTableSlots.merge(
      columnMenuBuilder: on(SlotKind.columnMenu) ? columnMenu : null,
      showFilterDialog: on(SlotKind.filterDialog) ? filterDialog : null,
      columnChooserBuilder: on(SlotKind.columnChooser) ? columnChooser : null,
      checkboxBuilder: on(SlotKind.checkbox) ? checkbox : null,
      choicePickerBuilder: on(SlotKind.choicePicker) ? choicePicker : null,
      showDatePicker: on(SlotKind.datePicker) ? datePicker : null,
      tooltipBuilder: on(SlotKind.tooltip) ? tooltip : null,
      columnPanelBuilder: on(SlotKind.columnPanel) ? columnPanel : null,
      showSideSheet: on(SlotKind.sideSheet) ? sideSheet : null,
      groupChipBuilder: on(SlotKind.groupChip) ? groupChip : null,
      swipeActionsBuilder: on(SlotKind.swipeActions) ? swipeActions : null,
      child: child,
    );
  }

  static MzTableColors _colors(BuildContext context) =>
      MzTableTokens.of(context).colors;

  static RoundedRectangleBorder _shape(BuildContext context) {
    final tokens = MzTableTokens.of(context);
    return RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(tokens.radii.large * 2),
      side: BorderSide(color: tokens.colors.outline),
    );
  }

  // ---- Column menu ---------------------------------------------------------

  /// A token-styled card listing [MzColumnMenuDetails.sections] with a
  /// glyph per entry, under the column's title; the table places it at
  /// [MzColumnMenuDetails.position], and a choice runs
  /// [MzColumnMenuDetails.choose].
  static Widget columnMenu(BuildContext context, MzColumnMenuDetails details) {
    final colors = _colors(context);
    final first = details.sections
        .expand((section) => section)
        .where((item) => item.enabled)
        .firstOrNull;
    final maxLabel = (MediaQuery.sizeOf(context).width - 112).clamp(
      120.0,
      300.0,
    );
    return Material(
      color: colors.surface,
      shape: _shape(context),
      elevation: 8,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 220, maxWidth: 400),
        child: IntrinsicWidth(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Text(
                  details.column.title ?? '${details.column.id}',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(color: colors.primary),
                ),
              ),
              for (final (index, section) in details.sections.indexed) ...[
                if (index > 0) Divider(color: colors.outline, height: 1),
                for (final item in section)
                  MenuItemButton(
                    autofocus: identical(item, first),
                    leadingIcon: Icon(
                      _menuIcon(item.action),
                      size: 18,
                      color: colors.primary,
                    ),
                    onPressed: item.enabled ? () => details.choose(item) : null,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxLabel),
                      child: Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 6),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _menuIcon(MzColumnMenuAction action) => switch (action) {
    MzColumnMenuAction.sortAscending => Icons.north,
    MzColumnMenuAction.sortDescending => Icons.south,
    MzColumnMenuAction.clearSort => Icons.swap_vert,
    MzColumnMenuAction.filter => Icons.filter_alt_outlined,
    MzColumnMenuAction.clearFilter => Icons.filter_alt_off_outlined,
    MzColumnMenuAction.group => Icons.workspaces_outline,
    MzColumnMenuAction.ungroup => Icons.workspaces_filled,
    MzColumnMenuAction.pinLeading => Icons.push_pin_outlined,
    MzColumnMenuAction.pinTrailing => Icons.push_pin,
    MzColumnMenuAction.unpin => Icons.pin_invoke_outlined,
    MzColumnMenuAction.pinUpToHere => Icons.view_week_outlined,
    MzColumnMenuAction.unpinLeading => Icons.view_column,
    MzColumnMenuAction.autoFit => Icons.fit_screen_outlined,
    MzColumnMenuAction.autoFitAll => Icons.fit_screen,
    MzColumnMenuAction.sizeToFit => Icons.width_full_outlined,
    MzColumnMenuAction.hide => Icons.visibility_off_outlined,
    MzColumnMenuAction.minimize => Icons.compress,
    MzColumnMenuAction.chooser => Icons.view_column_outlined,
    MzColumnMenuAction.custom => Icons.more_horiz,
  };

  // ---- Filter dialog -------------------------------------------------------

  /// A dialog with a search field and the distinct values as chips.
  static Future<void> filterDialog(
    BuildContext context,
    MzColumnFilterDetails details,
  ) => showDialog<void>(
    context: context,
    builder: (context) => _ChipFilterDialog(details: details),
  );

  // ---- Column chooser ------------------------------------------------------

  /// A card with one chip per column; selected chips are visible. The
  /// table shows it over a barrier and builds it again after each change.
  static Widget columnChooser(
    BuildContext context,
    MzColumnPanelDetails details,
  ) {
    final colors = _colors(context);
    final setVisible = details.setVisible;
    return Material(
      color: colors.surface,
      shape: _shape(context),
      elevation: 8,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                details.title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final column in details.columns)
                        FilterChip(
                          label: Text(column.title ?? '${column.id}'),
                          selected: details.isVisible(column.id),
                          selectedColor: colors.selection,
                          checkmarkColor: colors.primary,
                          onSelected: setVisible == null
                              ? null
                              : (on) => setVisible(column.id, visible: on),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton(
                  onPressed: details.onClose,
                  child: Text(MzTableLocalizations.of(context).done),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---- Editors -------------------------------------------------------------

  /// A round check pill instead of a Material checkbox.
  static Widget checkbox(
    BuildContext context,
    // Matches MzCheckboxBuilder.
    // ignore: avoid_positional_boolean_parameters
    bool? value,
    ValueChanged<bool?>? onChanged,
  ) {
    final colors = _colors(context);
    final checked = value ?? false;
    return InkWell(
      autofocus: true,
      customBorder: const StadiumBorder(),
      onTap: onChanged == null ? null : () => onChanged(!checked),
      child: AnimatedContainer(
        duration: MzTableTokens.of(context).motion.short,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: ShapeDecoration(
          shape: StadiumBorder(side: BorderSide(color: colors.outline)),
          color: checked ? colors.success : colors.surface,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              switch (value) {
                true => Icons.check,
                false => Icons.close,
                null => Icons.remove,
              },
              size: 14,
              color: checked ? colors.surface : colors.onSurface,
            ),
            const SizedBox(width: 4),
            Text(
              switch (value) {
                true => 'Yes',
                false => 'No',
                null => 'Not set',
              },
              style: TextStyle(
                fontSize: 12,
                color: checked ? colors.surface : colors.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A card listing the options; the current one is checked. The editor
  /// places it under the cell.
  static Widget choicePicker(
    BuildContext context,
    MzChoicePickerDetails details,
  ) {
    final colors = _colors(context);
    return Material(
      color: colors.surface,
      shape: _shape(context),
      elevation: 8,
      child: IntrinsicWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, label) in details.labels.indexed)
              MenuItemButton(
                autofocus: index == (details.current ?? 0),
                leadingIcon: Icon(
                  index == details.current
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 18,
                  color: colors.primary,
                ),
                onPressed: () => details.onPicked(index),
                child: Text(label),
              ),
          ],
        ),
      ),
    );
  }

  /// A calendar in a token-styled card with a "first / last" shortcut.
  static Future<DateTime?> datePicker(
    BuildContext context,
    MzDatePickerDetails details,
  ) => showDialog<DateTime>(
    context: context,
    builder: (context) {
      final colors = _colors(context);
      return Dialog(
        backgroundColor: colors.surface,
        shape: _shape(context),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: double.infinity,
                color: colors.primary,
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Pick a date',
                  style: TextStyle(color: colors.onPrimary),
                ),
              ),
              CalendarDatePicker(
                initialDate: details.initialDate,
                firstDate: details.firstDate,
                lastDate: details.lastDate,
                onDateChanged: (date) =>
                    Navigator.pop(context, details.valueOn(date)),
              ),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(
                      context,
                      details.valueOn(details.lastDate),
                    ),
                    child: const Text('Latest'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      MaterialLocalizations.of(context).cancelButtonLabel,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );

  // ---- Tooltips ------------------------------------------------------------

  /// A primary-coloured bubble with an info glyph.
  static Widget tooltip(BuildContext context, String message) {
    final tokens = MzTableTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: tokens.colors.primary,
        borderRadius: BorderRadius.circular(tokens.radii.large),
        boxShadow: [
          BoxShadow(
            color: tokens.colors.shadow.withValues(alpha: 0.2),
            blurRadius: 6,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.info_outline, size: 14, color: tokens.colors.onPrimary),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              message,
              style: TextStyle(color: tokens.colors.onPrimary, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  // ---- Context menu --------------------------------------------------------

  /// A panel with a heading and token colours at the menu's anchor, for
  /// `MzTable.contextMenuBuilder` (the 2.0 table has no menu slot: the
  /// app builds the menu, as with a `TextField`'s). An item without
  /// `onPressed` shows disabled; a choice closes the menu, then runs.
  static Widget contextMenu(
    BuildContext context,
    MzTableContextMenuDetails details,
    List<List<ContextMenuButtonItem>> sections,
  ) {
    final colors = _colors(context);
    // The first enabled entry takes focus, so the keyboard works at once.
    final first = sections
        .expand((section) => section)
        .where((item) => item.onPressed != null)
        .firstOrNull;
    final maxLabel = (MediaQuery.sizeOf(context).width - 112).clamp(
      120.0,
      260.0,
    );
    return CustomSingleChildLayout(
      delegate: DesktopTextSelectionToolbarLayoutDelegate(
        anchor: details.anchor,
      ),
      child: Material(
        color: colors.surfaceVariant,
        shape: _shape(context),
        elevation: 8,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 200, maxWidth: 360),
          child: IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                  child: Text(
                    'ROW ACTIONS',
                    style: TextStyle(
                      fontSize: 11,
                      letterSpacing: 1,
                      color: colors.primary,
                    ),
                  ),
                ),
                for (final (index, section) in sections.indexed) ...[
                  if (index > 0) const Divider(height: 9),
                  for (final item in section)
                    MenuItemButton(
                      autofocus: identical(item, first),
                      leadingIcon: Icon(
                        Icons.chevron_right,
                        size: 16,
                        color: colors.primary,
                      ),
                      onPressed: switch (item.onPressed) {
                        final run? => () {
                          details.hide();
                          run();
                        },
                        null => null,
                      },
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: maxLabel),
                        child: Text(
                          item.label ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---- Filter row ----------------------------------------------------------

  /// A rounded, filled search field for text boxes; null keeps the
  /// table's own box for the other kinds. Not a slot: the 2.0 table takes
  /// it as `MzTableFiltering.inputBuilder`.
  static Widget? filterInput(BuildContext context, MzColumnFilterField field) =>
      field.kind == MzFilterInputKind.text
      ? _PillFilterInput(field: field)
      : null;

  // ---- Columns panel & side sheet ------------------------------------------

  /// A list with a visibility switch, pin cycle, group toggle and move
  /// arrows per column.
  static Widget columnPanel(BuildContext context, MzColumnPanelDetails d) =>
      _CompactColumnPanel(details: d);

  /// A rounded sheet sliding in from the START edge.
  static Future<void> sideSheet(
    BuildContext context,
    MzSideSheetDetails details,
  ) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: details.title,
      barrierColor: _colors(context).shadow.withValues(alpha: 0.3),
      pageBuilder: (context, _, _) {
        final tokens = MzTableTokens.of(context);
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Material(
              color: tokens.colors.surface,
              shape: _shape(context),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                width: 340,
                height: double.infinity,
                child: details.builder(context, () => Navigator.pop(context)),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, _, child) => SlideTransition(
        position: Tween(
          begin: Offset(rtl ? 1 : -1, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
        child: child,
      ),
    );
  }

  // ---- Group chip ----------------------------------------------------------

  /// A primary pill with a remove glyph (none for drag feedback).
  static Widget groupChip(BuildContext context, MzGroupChipDetails details) {
    final colors = _colors(context);
    final remove = details.onRemove;
    return Material(
      type: MaterialType.transparency,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsetsDirectional.fromSTEB(10, 4, 4, 4),
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          color: colors.primary,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.workspaces_outline, size: 14, color: colors.onPrimary),
            const SizedBox(width: 4),
            Text(
              details.label,
              style: TextStyle(color: colors.onPrimary, fontSize: 12),
            ),
            if (remove != null)
              InkWell(
                customBorder: const CircleBorder(),
                onTap: remove,
                child: Tooltip(
                  message: details.removeTooltip ?? '',
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(Icons.close, size: 14, color: colors.onPrimary),
                  ),
                ),
              )
            else
              const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }

  // ---- Swipe actions -------------------------------------------------------

  /// Round icon buttons with the label underneath, on the row's surface.
  static Widget swipeActions(
    BuildContext context,
    MzSwipeActionsDetails details,
  ) {
    final colors = _colors(context);
    final theme = details.theme;
    return ColoredBox(
      color: colors.surfaceVariant,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (index, action) in details.actions.indexed)
            Builder(
              builder: (_) {
                final background =
                    action.color ??
                    (action.destructive
                        ? theme?.destructiveColor ?? colors.error
                        : theme?.color ?? colors.primary);
                final foreground =
                    action.foregroundColor ??
                    theme?.foregroundColor ??
                    colors.onPrimary;
                return SizedBox(
                  width: details.actionWidth,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton.filled(
                            style: IconButton.styleFrom(
                              backgroundColor: background,
                              foregroundColor: foreground,
                            ),
                            onPressed: () => details.perform(index),
                            icon: Icon(action.icon ?? Icons.bolt),
                          ),
                          Text(
                            action.label,
                            style: theme?.textStyle?.copyWith(
                              color: colors.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// The custom filter dialog: a "contains" field and value chips.
class _ChipFilterDialog extends StatefulWidget {
  const _ChipFilterDialog({required this.details});

  final MzColumnFilterDetails details;

  @override
  State<_ChipFilterDialog> createState() => _ChipFilterDialogState();
}

class _ChipFilterDialogState extends State<_ChipFilterDialog> {
  late final _text = TextEditingController(text: widget.details.query);
  late final Set<Object?> _checked = {...widget.details.checked};

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _apply(MzColumnFilterInput input) {
    widget.details.onChanged(input);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final details = widget.details;
    final values = details.values;
    final strings = MzTableLocalizations.of(context);
    final colors = MzTableTokens.of(context).colors;
    return Dialog(
      backgroundColor: colors.surface,
      shape: DemoSlots._shape(context),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 520),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.filter_alt_outlined, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      details.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _text,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: strings.containsHint,
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
                  filled: true,
                  fillColor: colors.surfaceVariant,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                ),
                onSubmitted: (text) => _apply(details.inputOf(text, _checked)),
              ),
              if (values != null) ...[
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final value in values)
                          FilterChip(
                            label: Text(details.format(value)),
                            selected: _checked.contains(value),
                            selectedColor: colors.selection,
                            checkmarkColor: colors.primary,
                            onSelected: (on) => setState(
                              () => on
                                  ? _checked.add(value)
                                  : _checked.remove(value),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => _apply(
                      MzColumnFilterInput(columnId: details.column.id),
                    ),
                    child: Text(strings.clear),
                  ),
                  FilledButton(
                    onPressed: () =>
                        _apply(details.inputOf(_text.text, _checked)),
                    child: Text(strings.apply),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The custom filter-row input: reports what was typed after a short
/// pause.
class _PillFilterInput extends StatefulWidget {
  const _PillFilterInput({required this.field});

  final MzColumnFilterField field;

  @override
  State<_PillFilterInput> createState() => _PillFilterInputState();
}

class _PillFilterInputState extends State<_PillFilterInput> {
  late final _text = TextEditingController(text: widget.field.input?.text);
  Timer? _debounce;

  @override
  void didUpdateWidget(_PillFilterInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    final text = widget.field.input?.text ?? '';
    if (text != (oldWidget.field.input?.text ?? '') && text != _text.text) {
      _debounce?.cancel();
      _text.text = text;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _changed(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _commit);
  }

  void _commit() {
    _debounce?.cancel();
    if (!mounted) return;
    final text = _text.text;
    if (text == (widget.field.input?.text ?? '')) return;
    widget.field.onChanged(
      MzColumnFilterInput(
        columnId: widget.field.column.id,
        text: text.isEmpty ? null : text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    final radius = BorderRadius.circular(20);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: TextField(
        controller: _text,
        onChanged: _changed,
        onSubmitted: (_) => _commit(),
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: colors.surfaceVariant,
          hintText: 'contains…',
          prefixIcon: Icon(Icons.search, size: 16, color: colors.primary),
          prefixIconConstraints: const BoxConstraints(minWidth: 28),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 6,
          ),
          border: OutlineInputBorder(
            borderRadius: radius,
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }
}

class _CompactColumnPanel extends StatelessWidget {
  const _CompactColumnPanel({required this.details});

  final MzColumnPanelDetails details;

  static MzColumnPin _nextPin(MzColumnPin pin) => switch (pin) {
    MzColumnPin.none => MzColumnPin.leading,
    MzColumnPin.leading => MzColumnPin.trailing,
    _ => MzColumnPin.none,
  };

  static bool _pinned(MzColumnPin pin) => pin != MzColumnPin.none;

  @override
  Widget build(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    final columns = details.columns;
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: colors.primary,
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    details.title,
                    style: TextStyle(color: colors.onPrimary, fontSize: 16),
                  ),
                ),
                if (details.onClose case final close?)
                  IconButton(
                    onPressed: close,
                    icon: Icon(Icons.close, color: colors.onPrimary),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              itemCount: columns.length,
              separatorBuilder: (_, _) =>
                  Divider(height: 1, color: colors.outline),
              itemBuilder: (context, index) {
                final column = columns[index];
                final id = column.id;
                final pin = details.pinOf(id);
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      Switch(
                        value: details.isVisible(id),
                        // Null: the table takes no visibility changes.
                        onChanged: switch (details.setVisible) {
                          final set? => (on) => set(id, visible: on),
                          null => null,
                        },
                      ),
                      Expanded(
                        child: Text(
                          column.title ?? '$id',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Pin: ${pin.name}',
                        visualDensity: VisualDensity.compact,
                        onPressed: switch (details.setPin) {
                          final set? => () => set(id, _nextPin(pin)),
                          null => null,
                        },
                        icon: Icon(
                          _pinned(pin)
                              ? Icons.push_pin
                              : Icons.push_pin_outlined,
                          size: 18,
                          color: colors.primary,
                        ),
                      ),
                      if (details.canGroup(id))
                        IconButton(
                          tooltip: 'Group',
                          visualDensity: VisualDensity.compact,
                          isSelected: details.isGrouped(id),
                          onPressed: () => details.setGrouped(
                            id,
                            grouped: !details.isGrouped(id),
                          ),
                          icon: const Icon(Icons.workspaces_outline, size: 18),
                          selectedIcon: Icon(
                            Icons.workspaces,
                            size: 18,
                            color: colors.primary,
                          ),
                        ),
                      IconButton(
                        tooltip: 'Move up',
                        visualDensity: VisualDensity.compact,
                        onPressed: details.canMove(id) && index > 0
                            ? () => details.move(id, index - 1)
                            : null,
                        icon: const Icon(Icons.arrow_upward, size: 18),
                      ),
                      IconButton(
                        tooltip: 'Move down',
                        visualDensity: VisualDensity.compact,
                        onPressed:
                            details.canMove(id) && index < columns.length - 1
                            ? () => details.move(id, index + 1)
                            : null,
                        icon: const Icon(Icons.arrow_downward, size: 18),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
