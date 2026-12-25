import 'package:flutter/material.dart';
import 'package:meta/meta.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_panel.dart';
import 'package:mz_table/src/grouping/mz_table_group_panel.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/material/mz_material_filter_dialog.dart'
    show mzPopMaterialDialog;
import 'package:mz_table/src/material/mz_material_table_slots.dart'
    show kMzMenuArrowShortcuts;
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableIconRole;

// ============================================================================
// The Material side sheet, columns panel, column chooser and group chip
// ============================================================================
//
// Of MzMaterialTableSlots. Ported from the 1.x table
// material/mz_material_panels.dart and mz_material_table_slots.dart (the
// column chooser).

// Width of the Material side sheet.
const _kSideSheetWidth = 320.0;

/// Shows the Material side sheet of [details]
/// (`MzMaterialTableSlots.showSideSheet`): a sheet sliding in at the end
/// edge over a barrier, on the nearest navigator; its content and the
/// barrier close it.
@internal
Future<void> mzShowMaterialSideSheet(
  BuildContext context,
  MzSideSheetDetails details,
) {
  final rtl = Directionality.of(context) == TextDirection.rtl;
  // showGeneralDialog, unlike showDialog, does not carry the opening
  // context's themes (the table's slots and strings among them) into the
  // route: capture them here.
  final themes = InheritedTheme.capture(
    from: context,
    to: Navigator.of(context).context,
  );
  var closed = false;
  Widget page(BuildContext context) => themes.wrap(
    Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: details.title,
        child: Material(
          elevation: 8,
          child: SizedBox(
            width: _kSideSheetWidth,
            height: double.infinity,
            child: Padding(
              // Clear of the keyboard, as a Dialog is.
              padding: MediaQuery.viewInsetsOf(context),
              child: SafeArea(
                child: details.builder(context, () {
                  if (closed) return;
                  closed = true;
                  mzPopMaterialDialog(context, ModalRoute.of(context));
                }),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return showGeneralDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    pageBuilder: (context, _, _) => page(context),
    // A tween chain, not a CurvedAnimation: the builder runs on every
    // frame of the slide, and each CurvedAnimation would stay listening.
    transitionBuilder: (context, animation, _, child) => SlideTransition(
      position: animation.drive(
        Tween(
          begin: Offset(rtl ? -1 : 1, 0),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOut)),
      ),
      child: child,
    ),
  );
}

/// The Material column chooser of [details]
/// (`MzMaterialTableSlots.columnChooser`): a dialog with a checkbox per column
/// and Done.
///
/// A column without [MzColumnAction.hide] can be shown, never hidden.
@internal
Widget mzMaterialColumnChooser(
  BuildContext context,
  MzColumnPanelDetails details,
) {
  final strings = MzTableLocalizations.of(context);
  final setVisible = details.setVisible;
  final visibleCount = details.columns
      .where((c) => details.isVisible(c.id))
      .length;
  return AlertDialog(
    title: Text(details.title),
    scrollable: true,
    content: SizedBox(
      width: 320,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (index, column) in details.columns.indexed)
            if (details.isVisible(column.id) case final visible)
              CheckboxListTile(
                // The first entry takes the focus, so the keys work.
                autofocus: index == 0,
                dense: true,
                value: visible,
                title: Text(column.labelOr(strings.untitledColumn)),
                onChanged:
                    setVisible != null &&
                        (!visible ||
                            (visibleCount > 1 &&
                                column.actions.contains(MzColumnAction.hide)))
                    ? (on) => setVisible(column.id, visible: on ?? false)
                    : null,
              ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: details.onClose, child: Text(strings.done)),
    ],
  );
}

/// The Material columns panel (`MzMaterialTableSlots.columnPanel`): a
/// title with Done (when it has [MzColumnPanelDetails.onClose]) over a
/// reorderable list with a visibility checkbox, a pin menu, a group-by
/// toggle and a drag handle per column, each where its callback is set.
@internal
class MzMaterialColumnPanel extends StatelessWidget {
  /// Creates an [MzMaterialColumnPanel] representing the panel of [details].
  const MzMaterialColumnPanel({required this.details, super.key});

  /// The columns and callbacks the panel shows.
  final MzColumnPanelDetails details;

  // A pin menu entry's label; the checked entry takes the focus as the
  // menu opens (its ink well's actions are above it), so the keys work
  // at once.
  static Widget _checkedLabel(String label, {required bool checked}) =>
      Focus(autofocus: checked, skipTraversal: true, child: Text(label));

  @override
  Widget build(BuildContext context) {
    final s = MzTableLocalizations.of(context);
    final cols = details.columns;
    final visibleCount = cols.where((c) => details.isVisible(c.id)).length;
    return Material(
      type: .transparency,
      child: LayoutBuilder(
        builder: (context, c) => c.maxWidth <= 0 || c.maxHeight <= 0
            ? const SizedBox.shrink()
            : Column(
                crossAxisAlignment: .stretch,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
                    child: Wrap(
                      alignment: .spaceBetween,
                      crossAxisAlignment: .center,
                      spacing: 8,
                      children: [
                        Text(
                          details.title,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (details.onClose case final close?)
                          TextButton(onPressed: close, child: Text(s.done)),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      itemCount: cols.length,
                      onReorderItem: (f, t) => details.move(cols[f].id, t),
                      itemBuilder: (ctx, i) =>
                          _row(ctx, s, cols[i], i, visibleCount: visibleCount),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    MzTableLocalizations strings,
    MzColumn column,
    int index, {
    required int visibleCount,
  }) {
    final id = column.id;
    final label = column.labelOr(strings.untitledColumn);
    final shown = details.pinOf(id).placement;
    final pinned = shown != MzColumnPin.none;
    final visible = details.isVisible(id);
    final grouped = details.isGrouped(id);
    final primary = Theme.of(context).colorScheme.primary;
    return ListTile(
      key: ValueKey<Object>(id),
      dense: true,
      horizontalTitleGap: 4,
      contentPadding: const EdgeInsetsDirectional.only(start: 4, end: 8),
      leading: Checkbox(
        autofocus: index == 0 && details.onClose != null,
        semanticLabel: label,
        value: visible,
        onChanged:
            details.setVisible != null &&
                (!visible ||
                    (visibleCount > 1 &&
                        column.actions.contains(MzColumnAction.hide)))
            ? (on) => details.setVisible!(id, visible: on ?? false)
            : null,
      ),
      title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        primary: false,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (details.setPin != null)
              PopupMenuButton<MzColumnPin>(
                tooltip: strings.pinColumn(label),
                padding: const EdgeInsets.all(4),
                icon: Icon(
                  pinned ? Icons.push_pin : Icons.push_pin_outlined,
                  color: pinned ? primary : null,
                ),
                iconSize: 18,
                initialValue: shown,
                enabled: column.actions.contains(MzColumnAction.pin),
                onSelected: (choice) => details.setPin!(id, choice),
                itemBuilder: (context) => [
                  for (final (pin, text) in [
                    (MzColumnPin.leading, strings.pinLeading),
                    (MzColumnPin.trailing, strings.pinTrailing),
                    (MzColumnPin.none, strings.unpin),
                  ])
                    _MzMenuArrows(
                      CheckedPopupMenuItem(
                        value: pin,
                        checked: shown == pin,
                        child: _checkedLabel(text, checked: shown == pin),
                      ),
                    ),
                ],
              ),
            if (details.canGroup(id))
              IconButton(
                iconSize: 18,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 32,
                ),
                isSelected: grouped,
                color: grouped ? primary : null,
                tooltip: grouped
                    ? strings.ungroup(label)
                    : strings.groupBy(label),
                icon: const Icon(Icons.workspaces_outline),
                selectedIcon: Icon(Icons.workspaces, color: primary),
                onPressed: () => details.setGrouped(id, grouped: !grouped),
              ),
            if (details.canMove(id))
              ReorderableDragStartListener(
                index: index,
                child: Tooltip(
                  message: strings.reorderColumn(label),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: MzTableThemeData.icon(
                      context,
                      MzTableIconRole.dragHandle,
                      size: 18,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// A popup menu entry whose Up and Down arrows move the focus between
// entries: the web's default shortcuts map the arrows to scrolling,
// which leaves a popup menu without arrow keys there.
class _MzMenuArrows<T> extends PopupMenuEntry<T> {
  const _MzMenuArrows(this.entry);

  final PopupMenuEntry<T> entry;

  @override
  double get height => entry.height;

  @override
  bool represents(T? value) => entry.represents(value);

  @override
  State<_MzMenuArrows<T>> createState() => _MzMenuArrowsState<T>();
}

class _MzMenuArrowsState<T> extends State<_MzMenuArrows<T>> {
  @override
  Widget build(BuildContext context) =>
      Shortcuts(shortcuts: kMzMenuArrowShortcuts, child: widget.entry);
}

/// The Material group chip (`MzMaterialTableSlots.groupChip`): an
/// [InputChip] with a delete button when the chip removes its column.
@internal
Widget mzMaterialGroupChip(BuildContext context, MzGroupChipDetails details) =>
    Material(
      type: MaterialType.transparency,
      child: InputChip(
        label: Text(details.label),
        visualDensity: VisualDensity.compact,
        onDeleted: details.onRemove,
        deleteButtonTooltipMessage: details.removeTooltip,
      ),
    );
