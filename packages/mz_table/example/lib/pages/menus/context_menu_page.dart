import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/data/table_text.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The row context menu: default copy entries, custom sections, disabled
/// entries and what a request carries.
class ContextMenuPage extends StatefulWidget {
  const ContextMenuPage({super.key});

  @override
  State<ContextMenuPage> createState() => _ContextMenuPageState();
}

class _ContextMenuPageState extends State<ContextMenuPage>
    with EmployeeTableData {
  final _log = EventLog();
  final List<Employee> _pinned = [];

  /// Deleted rows with where they were, for undo, newest last.
  bool _menu = true;

  /// The table's own menu (MzTableContextMenu, in sections) instead of
  /// Material's (MzTableMaterialContextMenu, one list).
  bool _plain = false;
  bool _defaults = true;
  bool _custom = true;
  bool _columnSection = true;
  bool _disabled = true;
  bool _noMenu = false;
  bool _rangeSelection = false;
  bool _copyHeaders = false;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => columns.compact();

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  void _togglePin(Employee e) =>
      setState(() => _pinned.contains(e) ? _pinned.remove(e) : _pinned.add(e));

  /// Deletes [e] as an undoable step of the data's edits.
  void _delete(Employee e) {
    _pinned.remove(e);
    data.edits.remove(data.keyOf(e));
    _log.add('Deleted ${e.name}');
  }

  void _undo() {
    data.undo();
    _log.add('Undo');
  }

  /// The rows with the pins first, while there are pins.
  ListRows<Employee>? _withPins;

  @override
  Employee? itemAt(int row) =>
      _withPins == null ? data.itemAt(row) : _withPins!.itemAt(row);

  /// The pinned rows first (MzTablePinning.leadingRowCount), then the rest.
  MzTableDelegate get _delegate {
    if (_pinned.isEmpty) {
      _withPins = null;
      return data.rows;
    }
    return _withPins = ListRows<Employee>([
      ..._pinned,
      for (final e in data.shown)
        if (!_pinned.contains(e)) e,
    ], keyOf: data.keyOf);
  }

  /// The cells of table row [row] in the shown columns, tab separated.
  String _rowText(int row) =>
      [for (final column in data.shownColumns) TableText.cell(column, row)]
          .join('\t');

  ContextMenuButtonItem _item(
    MzTableContextMenuDetails details,
    String label,
    VoidCallback? action,
  ) => ContextMenuButtonItem(
    label: label,
    onPressed: action == null
        ? null
        : () {
            details.hide();
            action();
          },
  );

  Widget _buildMenu(BuildContext context, MzTableContextMenuDetails details) {
    final e = itemAt(details.index);
    if (e == null) return const SizedBox.shrink();
    final column = switch (details.cell) {
      final cell? => data.column(cell.column),
      null => null,
    };
    final p = details.anchor;
    _log.add(
      'contextMenu: row ${e.id} (${e.name}), index ${details.index}, '
      'column ${column?.id}, anchor '
      '(${p.dx.toStringAsFixed(0)}, ${p.dy.toStringAsFixed(0)})',
    );
    if (_noMenu) return const SizedBox.shrink();
    final pinned = _pinned.contains(e);
    final menuDetails = _defaults
        ? details
        : MzTableContextMenuDetails(
            anchor: details.anchor,
            index: details.index,
            rowKey: details.rowKey,
            cell: details.cell,
            hide: details.hide,
            rowActions: details.rowActions,
            animation: details.animation,
          );
    final sections = [
      if (_defaults)
        [
          _item(details, 'Copy row', () {
            unawaited(
              Clipboard.setData(ClipboardData(text: _rowText(details.index))),
            );
            _log.add('Copied row ${e.id}');
          }),
        ],
      if (_custom)
        [
          _item(details, pinned ? 'Unpin' : 'Pin to top', () {
            _togglePin(e);
            _log.add('${pinned ? 'Unpinned' : 'Pinned'} ${e.name}');
          }),
          _item(
            details,
            'Log row',
            () => _log.add(
              'Row ${e.id}: ${e.name}, ${e.department}, ${e.city}, '
              '${e.salary.toStringAsFixed(0)}',
            ),
          ),
          _item(details, 'Delete row', () => _delete(e)),
          if (_disabled) _item(details, 'Archive (no permission)', null),
        ],
      if (_columnSection && column != null)
        [
          _item(
            details,
            'Sort by ${column.title}',
            () => data.sortKeys = [MzSortKey(column.id)],
          ),
          _item(
            details,
            'Hide ${column.title}',
            () => data.setColumnsVisible([column.id], visible: false),
          ),
        ],
    ];
    return _plain
        ? MzTableContextMenu(details: menuDetails, sections: sections)
        : MzTableMaterialContextMenu(
            details: menuDetails,
            buttonItems: [for (final section in sections) ...section],
          );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => GalleryPage(
    title: 'Context menu',
    description:
        'Right-click (or long-press, or two-finger click) a row. '
        'contextMenuBuilder gets MzTableContextMenuDetails (the row, its '
        'index, the cell under the pointer, the global anchor; logged '
        'below, plus hide and copy) and builds the menu: here '
        'MzTableMaterialContextMenu from package:mz_table/material.dart, '
        "with Copy (MzTableClipboard) first and the page's "
        "ContextMenuButtonItems after it, or the table's own "
        'MzTableContextMenu, whose sections show between dividers in the '
        "table theme's menu panel (the tokens' colours without "
        'MzMaterialTableTheme). Keep or drop Copy, add your own '
        'entries, disable one (onPressed: null), or build an empty widget '
        'for no menu. Try Pin to top (pinned rows come first: '
        'MzTablePinning.leadingRowCount), Delete row (Ctrl/Cmd+Z or Undo puts it back) and '
        'the column section, which depends on the column you clicked. '
        'From the keyboard, focus a row (arrow keys) and press Shift+F10 '
        'or the ContextMenu key.',
    table: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undo,
        const SingleActivator(LogicalKeyboardKey.keyZ, meta: true): _undo,
      },
      child: MzTableTheme.merge(
        data: MzTableThemeData(
          rowDecoration: WidgetStateProperty.fromMap({
            WidgetState.selected: MzRowDecoration(
              color: MzTableTokens.of(context).colors.selection,
            ),
          }),
        ),
        child: MzTable(
          delegate: _delegate,
          columns: data.columns,
          columnHiding: columnHiding,
          controller: controller,
          sorting: data.sorting,
          pinning: MzTablePinning(
            budget: pinBudget,
            leadingRowCount: _pinned.length,
          ),
          selection: data.rowSelection(
            cells: _rangeSelection ? const MzTableSelection.cells() : null,
          ),
          navigation: const MzTableNavigation.rows(),
          clipboard: MzTableClipboard(copyHeaders: _copyHeaders),
          contextMenuBuilder: _menu ? _buildMenu : null,
        ),
      ),
    ),
    below: EventLogView(log: _log, height: 90),
    controls: [
      ControlSection(
        title: 'Menu',
        children: [
          SwitchControl(
            label: 'Context menu',
            help: 'contextMenuBuilder (null: none)',
            value: _menu,
            onChanged: (v) => setState(() => _menu = v),
          ),
          SwitchControl(
            label: 'Sections (MzTableContextMenu)',
            help: 'off: MzTableMaterialContextMenu (one list)',
            value: _plain,
            onChanged: (v) => setState(() => _plain = v),
          ),
          SwitchControl(
            label: 'Keep the copy entries',
            help: 'details.copy (Copy) and a Copy row entry',
            value: _defaults,
            onChanged: (v) => setState(() => _defaults = v),
          ),
          SwitchControl(
            label: 'Row section',
            help: 'ContextMenuButtonItem(label:, onPressed:)',
            value: _custom,
            onChanged: (v) => setState(() => _custom = v),
          ),
          SwitchControl(
            label: 'Disabled entry',
            help: 'ContextMenuButtonItem(onPressed: null)',
            value: _disabled,
            onChanged: (v) => setState(() => _disabled = v),
          ),
          SwitchControl(
            label: 'Column section',
            help: 'from MzTableContextMenuDetails.cell',
            value: _columnSection,
            onChanged: (v) => setState(() => _columnSection = v),
          ),
          SwitchControl(
            label: 'Build an empty menu',
            help: 'SizedBox.shrink() shows nothing (the call still arrives)',
            value: _noMenu,
            onChanged: (v) => setState(() => _noMenu = v),
          ),
        ],
      ),
      ControlSection(
        title: 'What Copy copies',
        children: [
          SwitchControl(
            label: 'Range selection',
            help: 'MzTableSelection.rows(cells: MzTableSelection.cells())',
            value: _rangeSelection,
            onChanged: (v) => setState(() => _rangeSelection = v),
          ),
          SwitchControl(
            label: 'Copy with headers',
            help: 'MzTableClipboard(copyHeaders: true)',
            value: _copyHeaders,
            onChanged: (v) => setState(() => _copyHeaders = v),
          ),
          const HintControl(
            'Copy takes the active cell range, else the selected rows '
            '(click rows to select them), else the clicked cell. Copy row '
            'always copies the clicked row. Paste somewhere to check.',
          ),
        ],
      ),
      ControlSection(
        title: 'Rows',
        children: [
          ActionsControl(
            actions: {
              'Undo': data.canUndo ? _undo : null,
              'Clear pins': _pinned.isEmpty
                  ? null
                  : () => setState(_pinned.clear),
              'Show all columns': () => data.setColumnsVisible([
                for (final c in data.leaves) c.id,
              ], visible: true),
            },
          ),
          ReadoutControl(
            listenable: data,
            text: () =>
                'pinned: ${_pinned.map((e) => e.id).join(', ')}\n'
                'rows: ${data.shown.length}',
          ),
        ],
      ),
    ],
  );
}
