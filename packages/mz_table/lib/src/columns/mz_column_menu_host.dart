import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_hiding.dart';
import 'package:mz_table/src/columns/mz_column_menu.dart';
import 'package:mz_table/src/columns/mz_column_panel.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_resizing.dart';
import 'package:mz_table/src/filtering/mz_table_filtering.dart';
import 'package:mz_table/src/filtering/mz_value_checklist.dart';
import 'package:mz_table/src/grouping/mz_table_grouping.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_table_keys.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/sorting/mz_table_sorting.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_slots.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

/// The column menu's side of a table's State ([MzSliverTable.columnMenu]): what
/// opens it (a right click on a header cell, the menu button of the hovered
/// header cell, the context menu key on the cursor's column), its entries from
/// the features as they are when it opens, and the changes a chosen entry
/// reports.
///
/// A State mixin, as `EditableTextState`'s role mixins are; the table's one
/// menu anchor shows it (R9). Its fit and size entries are the resize session's
/// actions, named in `on` as `RenderProxyBoxMixin` names the mixins it builds
/// on (contract A4).
@internal
mixin MzColumnMenuHost on State<MzSliverTable>, MzColumnResizeSession {
  /// The table's keys, which hold its one menu anchor and the columns and
  /// controller it shows (`MzTableKeys.plan`, `MzTableKeys.controller`); null
  /// without keys.
  ///
  /// As `TextSelectionGestureDetectorBuilderDelegate` reaches `EditableText`
  /// through `editableTextKey`.
  MzTableKeysState? get menuKeys;

  /// The table's resolved theme.
  MzTableThemeData get theme;

  /// The width of the table's rows now, or null before its first layout.
  @override
  double? get columnsWidth;

  /// Returns whether [column] has a menu: the table has one and the column does
  /// not opt out (the checkbox column has none).
  bool hasColumnMenu(MzColumn column) =>
      widget.columnMenu != null &&
      column.can(.menu) &&
      column.id != widget.selection?.checkboxColumn?.id;

  /// Returns whether the header cell of [column] shows the mouse on it: it has
  /// a menu button, or the theme styles a hovered label
  /// (`MzHeaderLabelStyle.hovered`).
  bool headerHovers(MzColumn column) =>
      hasColumnMenu(column) ||
      (theme.headerCellTheme.labelStyle?.hovered != null &&
          column.id != widget.selection?.checkboxColumn?.id);

  /// The header column the mouse is over whose cell shows it (its menu
  /// button shows, its label takes the hovered style): the header cell
  /// (row -1) of the table's one [hover], when its column of [plan]
  /// [headerHovers].
  Object? hoveredColumnOf(MzColumnPlan plan, MzTableVicinity? hover) {
    if (hover == null || hover.row != -1) return null;
    final column = plan.columnById(hover.column);
    return column != null && headerHovers(column) ? column.id : null;
  }

  /// The menu button of the hovered header cell of [column] ([hovered] is the
  /// hovered header column, [hoveredColumnOf]), at the cell's end; null for
  /// another column, unless [always] (a parts builder's button,
  /// `MzHeaderCellParts.menuButton`).
  ///
  /// A tap on it opens the menu under it. Hover only: it adds no semantics (the
  /// header cell's own tap sorts; the keys open the menu).
  Widget? columnMenuButton(
    BuildContext context,
    MzColumn column,
    Object? hovered, {
    bool always = false,
    bool inParts = true,
  }) {
    if (!hasColumnMenu(column) || (!always && hovered != column.id)) {
      return null;
    }
    final theme = MzTableScope.of(context).theme;
    Widget button = GestureDetector(
      behavior: .opaque,
      excludeFromSemantics: true,
      onTapUp: (d) => openColumnMenu(column.id, d.globalPosition),
      child: Padding(
        padding: const .symmetric(horizontal: 4),
        child: MzTableThemeData.icon(
          context,
          .menu,
          size: theme.headerCellTheme.menuIconSize ?? 16,
        ),
      ),
    );
    final resizing = widget.columnResizing;
    if (resizing != null && resizing.resizes(column)) {
      var outerEnd = 0.0;
      if (inParts) {
        final dir = Directionality.of(context);
        final resolved =
            (column.headerStyle?.padding ??
                    theme.headerCellTheme.labelPadding ??
                    const EdgeInsets.symmetric(horizontal: 8))
                .resolve(dir);
        outerEnd = dir == .rtl ? resolved.left : resolved.right;
      }
      final clearance = math.max<double>(
        0,
        resizing.theme.handleWidth - outerEnd,
      );
      if (clearance > 0) {
        button = Padding(
          padding: EdgeInsetsDirectional.only(end: clearance),
          child: button,
        );
      }
    }
    return button;
  }

  /// The context menu key on the cursor's column [id] (the table has no
  /// header focus): its menu opens under its header cell, or at the cell
  /// [fallback] (global) when the header is not laid out.
  void openColumnMenuByKey(Object id, Offset fallback) {
    if (menuKeys?.widget.plan.columnById(id) == null) return;
    final row = mzDataRowWhere(
      context.findRenderObject(),
      (_) => true,
      role: .header,
    );
    final rect = row != null && row.hasSize ? row.cellRectOf(id) : null;
    final rtl = Directionality.of(context) == .rtl;
    openColumnMenu(
      id,
      row == null || rect == null
          ? fallback
          : row.localToGlobal(rtl ? rect.bottomRight : rect.bottomLeft),
    );
  }

  /// Opens column [id]'s menu ([MzSliverTable.columnMenu]) at the global
  /// [position], in the table's one menu anchor.
  ///
  /// The rows build nothing.
  void openColumnMenu(Object id, Offset position) {
    if (menuKeys?.commitOpenEdit() ?? true) {
      menuKeys?.openColumnMenu(id, position);
    }
  }

  /// Column [id]'s menu at [position]: its entries from the features and
  /// the table's width as they are now, made again on every build of the
  /// anchor's overlay (A7, as a `PopupMenuButton`'s items build from its
  /// item); null when the column is gone or has no menu (the open menu
  /// closes).
  MzColumnMenuDetails? columnMenuOf(Object id, Offset position) {
    final (settings, keys) = (widget.columnMenu, menuKeys);
    final plan = keys?.widget.plan;
    final column = plan?.leavesById[id];
    if (settings == null || column == null || !hasColumnMenu(column)) {
      return null;
    }
    final shown = shownColumnPins(plan!, columnsWidth ?? 0);
    final pin = shown.where((e) => e.$1.id == column.id).firstOrNull?.$2;
    final sorting = widget.sorting;
    final filtering = widget.filtering;
    final slots = MzTableSlots.maybeOf(keys?.context ?? context);
    final defaults = mzColumnMenuDefaults(
      MzTableLocalizations.of(context),
      column,
      sorting: sorting != null && sorting.sorts(column),
      sorted: sorting?.orderOf(column.id) != null,
      pins: widget.pinning?.onPinChanged != null,
      shown: pin ?? .none,
      hasLeadingPins: shown.any((e) => e.$2 == .leading && e.$1.can(.pin)),
      grouped: switch (widget.grouping) {
        final g? when g.onGroupingChanged != null => g.groupedColumns.contains(
          column.id,
        ),
        _ => null,
      },
      filtered:
          filtering?.onChanged != null && filtering!.isFiltered(column.id),
      fits: widget.columnResizing?.resizes(column) ?? false,
      hides: widget.columnHiding?.onChanged != null,
      minimized: plan.isMinimized(column.id),
      filters:
          settings.filterDialog &&
          filtering?.onChanged != null &&
          filtering!.kindOf(column) != .none &&
          (slots?.showFilterDialog != null || slots?.showFilterBox != null),
      chooser:
          settings.columnChooser &&
          widget.columnHiding?.onChanged != null &&
          slots?.columnChooserBuilder != null,
    );
    final sections =
        settings.builder?.call(
          MzColumnMenuRequest(
            column: column,
            position: position,
            controller: keys!.widget.controller,
          ),
          defaults,
        ) ??
        defaults;
    if (sections.every((section) => section.isEmpty)) return null;
    return MzColumnMenuDetails(
      column: column,
      position: position,
      sections: List<List<MzColumnMenuItem>>.unmodifiable([
        for (final section in sections)
          if (section.isNotEmpty) List<MzColumnMenuItem>.unmodifiable(section),
      ]),
      onChosen: (item) => _choose(column.id, item),
      hide: keys!.closeMenu,
    );
  }

  /// The shown leaf columns of [plan] in display order at the rows'
  /// [width], each with the side it shows pinned to (the pin budget may
  /// release pins).
  static List<(MzColumn, MzColumnPin)> shownColumnPins(
    MzColumnPlan plan,
    double width,
  ) {
    final solution = plan.solve(width);
    final leading = solution.leadingIds.toSet();
    final trailing = solution.trailingIds.toSet();
    return [
      for (final c in plan.displayLeavesAt(width))
        (
          c,
          leading.contains(c.id)
              ? .leading
              : trailing.contains(c.id)
              ? .trailing
              : .none,
        ),
    ];
  }

  // Reports column [id]'s chosen [item] through the feature that owns it,
  // as the features are when it is chosen.
  void _choose(Object id, MzColumnMenuItem item) {
    final plan = mounted && widget.columnMenu != null
        ? menuKeys?.widget.plan
        : null;
    if (plan == null) return;
    final shown = shownColumnPins(plan, columnsWidth ?? 0);
    void pin(MzColumnPinChange? change) {
      final onPinChanged = widget.pinning?.onPinChanged;
      if (onPinChanged != null &&
          change != null &&
          (change.pins.isNotEmpty || change.order != null)) {
        onPinChanged(change);
      }
    }

    void sort(MzSortOrder? order) {
      final sorting = widget.sorting;
      if (sorting == null) return;
      sorting.onSort(
        MzSortChange(
          columnId: id,
          order: order,
          keys: List.unmodifiable([
            if (order != null)
              MzSortKey(id, order)
            else
              for (final key in sorting.shownKeys)
                if (key.columnId != id) key,
          ]),
        ),
      );
    }

    switch (item.action) {
      case .sortAscending:
        sort(.ascending);
      case .sortDescending:
        sort(.descending);
      case .clearSort:
        sort(null);
      case .group || .ungroup:
        final grouping = widget.grouping;
        grouping?.onGroupingChanged?.call(
          MzGroupingChange(
            List.unmodifiable([
              for (final c in grouping.groupedColumns)
                if (c != id) c,
              if (item.action == .group) id,
            ]),
          ),
        );
      case .pinLeading:
        pin(mzPinChange(shown, id, .leading));
      case .pinTrailing:
        pin(mzPinChange(shown, id, .trailing));
      case .unpin:
        pin(mzPinChange(shown, id, .none));
      case .pinUpToHere:
        pin(mzPinUpToChange(shown, [for (final c in plan.allLeaves) c.id], id));
      case .unpinLeading:
        pin(mzUnpinLeadingChange(shown));
      case .clearFilter:
        widget.filtering?.onChanged?.call(
          MzFilterChange(MzColumnFilterInput(columnId: id)),
        );
      case .autoFit:
        fitColumnByUser(id);
      case .autoFitAll:
        fitAllColumnsByUser();
      case .sizeToFit:
        sizeColumnsToFitByUser();
      case .hide:
        if (plan.columnById(id)?.can(.hide) ?? false) {
          widget.columnHiding?.onChanged?.call(
            MzColumnVisibilityChange([id], visible: false),
          );
        }
      case .minimize:
        if (plan.columnById(id)?.can(.minimize) ?? false) {
          widget.columnHiding?.onChanged?.call(
            MzColumnMinimizeChange([id], minimized: !plan.isMinimized(id)),
          );
        }
      case .filter:
        _showFilter(id);
      case .chooser:
        // None without its slot, as the 1.x table showed none.
        if (MzTableSlots.maybeOf(context)?.columnChooserBuilder != null) {
          menuKeys?.openColumnDialog((column: id));
        }
      case .custom:
        if (item.onSelected?.call() case final Future<void> done) {
          unawaited(done);
        }
    }
  }

  // Shows the "Filter…" dialog of the column with [id] on a route, as
  // the 1.x table did: with a checklist and the app's counts (read once, as it
  // opens), the value checklist ([MzTableSlots.showFilterDialog]), else
  // the column's box ([MzTableSlots.showFilterBox]); none without the
  // slot. Each reports through `MzTableFiltering.onChanged` and shows
  // what it opened with, as `showDialog`'s content does.
  void _showFilter(Object id) {
    final column = menuKeys?.widget.plan.columnById(id);
    final filtering = widget.filtering;
    if (column == null || filtering == null) return;
    final dialogContext = menuKeys?.context ?? context;
    final slots = MzTableSlots.maybeOf(dialogContext);
    final strings = MzTableLocalizations.of(dialogContext);
    final field = MzColumnFilterField(
      column: column,
      kind: filtering.kindOf(column),
      input: filtering.inputs[id],
      onChanged: (input) {
        if (mounted) widget.filtering?.onChanged?.call(MzFilterChange(input));
      },
      values: () => mounted ? widget.filtering?.valuesFor?.call(column) : null,
      label: strings.filterRowLabel(column.labelOr(strings.untitledColumn)),
      invalid: filtering.invalid.contains(id),
    );
    final checklist = widget.columnMenu?.checklist;
    final counts = checklist == null ? null : filtering.countsFor?.call(column);
    final name = column.labelOr(strings.untitledColumn);
    unawaited(
      counts != null
          ? slots?.showFilterDialog?.call(
              dialogContext,
              MzColumnFilterDetails.of(
                field,
                title: strings.filterTitle(name),
                checklist: checklist,
                counts: counts,
              ),
            )
          : slots?.showFilterBox?.call(dialogContext, field),
    );
  }

  /// The open column chooser (`MzTableMenuAnchor.openColumnDialog`), built
  /// from the table as it is now ([MzTableSlots.columnChooserBuilder]):
  /// it reports through `MzColumnHiding.onChanged` and shows the app's
  /// columns once the app gives them back.
  Widget buildColumnDialog(BuildContext context, MzColumnDialog dialog) {
    final builder = MzTableSlots.maybeOf(context)?.columnChooserBuilder;
    if (builder == null) return const SizedBox.shrink();
    return MzColumnPanel(
      columns: widget.columns,
      hiding: widget.columnHiding,
      onClose: menuKeys?.closeMenu,
      builder: builder,
    );
  }
}

/// Builds the header row with what its cells show of the table's screen
/// state ([look]: the hovered column, [MzColumnMenuHost.hoveredColumnOf],
/// and the keyboard's header cell), again only when that changes, as
/// [listenable] notifies: a `ValueListenableBuilder` of the part of the
/// hover the header shows, as an `InkWell` builds again only when its own
/// hovered state flips, so the mouse moving over the body builds no
/// header.
@internal
class MzHeaderLook extends StatefulWidget {
  /// Creates an [MzHeaderLook] representing the header [builder] over
  /// [listenable].
  const MzHeaderLook({
    required this.listenable,
    required this.look,
    required this.builder,
    super.key,
  });

  /// What the look follows (the table's one hover; the cursor and the
  /// focus too, when the theme styles a focused label).
  final Listenable listenable;

  /// What the header's cells show now, compared with `==`.
  final Object? Function() look;

  /// Builds the header.
  final WidgetBuilder builder;

  @override
  State<MzHeaderLook> createState() => _MzHeaderLookState();
}

class _MzHeaderLookState extends State<MzHeaderLook> {
  Object? _look;

  @override
  void initState() {
    super.initState();
    _look = widget.look();
    widget.listenable.addListener(_changed);
  }

  @override
  void didUpdateWidget(MzHeaderLook oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listenable != widget.listenable) {
      oldWidget.listenable.removeListener(_changed);
      widget.listenable.addListener(_changed);
    }
    _look = widget.look();
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final look = widget.look();
    if (look != _look) setState(() => _look = look);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
