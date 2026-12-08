import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/pages/editing/editing_widgets.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Every built-in cell editor plus a custom one, and the ways to start an
/// edit.
class EditorsPage extends StatefulWidget {
  const EditorsPage({super.key});

  @override
  State<EditorsPage> createState() => _EditorsPageState();
}

class _EditorsPageState extends State<EditorsPage> with EmployeeTableData {
  bool _cellNavigation = true;
  MzEditTrigger _trigger = MzEditTrigger.focusedTap;
  bool _selectAllOnEdit = false;
  bool _tabToEditable = false;
  MzEnterMove _enterMove = MzEnterMove.stay;
  bool _inputFieldLook = false;
  bool _useEditorHost = false;
  String _savingStyleChoice = 'off';
  final Map<Object, Set<Object>> _saving = {};
  final List<Timer> _savingTimers = [];
  final _log = EventLog();
  final _current = ValueNotifier<Employee?>(null);
  Object? _lastColumn;
  bool _wasActive = false;

  @override
  bool get editable => true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(pin: MzColumnPin.leading),
    _email(columns),
    _projects(columns),
    columns.salary(),
    columns.startDate(),
    columns.active(),
    columns.remote(),
    columns.level(),
    columns.department(),
    _rating(columns),
    columns.bio(),
  ];

  /// A text editor with an email keyboard, or a caller-owned Material
  /// [TextField] wrapped in [MzCellEditorHost] when [_useEditorHost] is on.
  MzColumn _email(EmployeeColumns columns) => columns.column(
    MzColumn(
      id: 'email',
      title: 'Email',
      width: columns.width('email', 230),
      editor: _useEditorHost ? _emailHostEditor : _emailEditor,
    ),
    text: (e) => e.email,
    validate: (e, value) =>
        '${value ?? ''}'.contains('@') ? null : 'Enter an email address',
    write: (e, value) => e..email = '${value ?? ''}',
  );

  static Widget _emailEditor(
    BuildContext context,
    MzTableVicinity cell,
    MzEditDraft draft,
  ) => MzCellTextEditor(
    cell: cell,
    draft: draft,
    keyboardType: TextInputType.emailAddress,
  );

  static Widget _emailHostBuilder(
    BuildContext context,
    MzCellEditorController editor,
  ) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
    child: TextField(
      focusNode: editor.focusNode,
      controller: editor.textController,
      keyboardType: TextInputType.emailAddress,
      onSubmitted: (_) => editor.commit(),
      decoration: const InputDecoration(
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        border: OutlineInputBorder(),
      ),
    ),
  );

  static Widget _emailHostEditor(
    BuildContext context,
    MzTableVicinity cell,
    MzEditDraft draft,
  ) => MzCellEditorHost(cell: cell, draft: draft, builder: _emailHostBuilder);

  /// A text editor that only accepts up to two digits.
  MzColumn _projects(EmployeeColumns columns) => columns.column(
    MzColumn(
      id: 'projects',
      title: 'Projects (digits)',
      width: columns.width('projects', 130),
      numeric: true,
      parse: (text) =>
          int.tryParse(text.trim()) ??
          (throw const FormatException('Whole number')),
      editor: _projectsEditor,
    ),
    value: (e) => e.projects,
    text: (e) => '${e.projects}',
    write: (e, value) => e..projects = value is int ? value : e.projects,
  );

  static Widget _projectsEditor(
    BuildContext context,
    MzTableVicinity cell,
    MzEditDraft draft,
  ) => MzCellTextEditor(
    cell: cell,
    draft: draft,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(2),
    ],
  );

  /// A custom editor widget editing the table's draft.
  MzColumn _rating(EmployeeColumns columns) => columns.column(
    MzColumn(
      id: 'rating',
      title: 'Rating (custom)',
      width: columns.width('rating', 140),
      cellStyle: MzCellStyle.from(
        textStyle: TextStyle(color: columns.colors.warning),
      ),
      editor: RatingStarsEditor.build,
    ),
    value: (e) => e.rating,
    text: (e) => '★' * e.rating,
    validate: (e, value) =>
        value is int && value >= 1 && value <= 5 ? null : 'Rating is 1 to 5',
    write: (e, value) => e..rating = value is int ? value : e.rating,
  );

  /// The cursor (`MzTableController.cursor`) is there from the start:
  /// listen to it, and show the read-out from the first frame.
  @override
  void didCreateData() => controller.cursor.addListener(_onCursor);

  /// Whether the last edit ended by Escape (its `MzCellEditEnd`).
  bool _cancelled = false;

  void _onCursor() {
    final position = controller.cursor.value;
    final active = position != null && position.active;
    final row = position == null ? null : itemAt(position.row);
    if (active && row != null) {
      if (!identical(_current.value, row) || position.column != _lastColumn) {
        _log.add('editing ${row.id} / ${position.column}');
      }
      _current.value = row;
      _lastColumn = position.column;
      _wasActive = true;
    } else if (_wasActive && !active) {
      _wasActive = false;
      _lastColumn = null;
      _log.add(_cancelled ? 'edit cancelled (Escape)' : 'edit ended');
    }
    if (!active && row != null) _current.value = row;
  }

  @override
  void dispose() {
    for (final timer in _savingTimers) {
      timer.cancel();
    }
    _savingTimers.clear();
    controller.cursor.removeListener(_onCursor);
    _current.dispose();
    _log.dispose();
    super.dispose();
  }

  static void _customSavingPainter(
    Canvas canvas,
    Rect rect,
    double progress,
    Color color,
    TextDirection textDirection,
  ) {
    final width = (rect.width * 0.35).clamp(12.0, 44.0);
    final travel = rect.width - width;
    final dx = rect.left + travel * (0.5 - 0.5 * (1 - 2 * progress).abs());
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(dx, rect.bottom - 3, width, 3),
        const Radius.circular(1.5),
      ),
      Paint()..color = color,
    );
  }

  MzCellSavingStyle? get _resolvedSavingStyle => switch (_savingStyleChoice) {
    'line' => MzCellSavingStyle.line,
    'shimmer' => MzCellSavingStyle.shimmer,
    'spinner' => MzCellSavingStyle.spinner,
    'dot' => MzCellSavingStyle.dot,
    'custom' => MzCellSavingStyle.none,
    _ => null,
  };

  void _simulateAsyncSave(Object rowKey, Object columnId) {
    if (_savingStyleChoice == 'off') return;
    setState(() {
      (_saving[rowKey] ??= <Object>{}).add(columnId);
    });
    late final Timer timer;
    timer = Timer(const Duration(milliseconds: 800), () {
      _savingTimers.remove(timer);
      if (!mounted) return;
      setState(() {
        final cols = _saving[rowKey];
        cols?.remove(columnId);
        if (cols != null && cols.isEmpty) _saving.remove(rowKey);
      });
    });
    _savingTimers.add(timer);
  }

  void _edit(Object column) {
    if (data.shown.isEmpty) return;
    controller.cursor.value = MzCellPosition(
      row: 0,
      rowKey: data.rowKey(0),
      column: column,
      active: true,
    );
  }

  static String _describe(MzCellPosition position) =>
      '${position.active ? 'active' : 'focusCell'}: '
      '${position.rowKey ?? position.row} / ${position.column}';

  /// Closes the open editor from code; its draft is dropped, nothing is
  /// reported.
  void _endEdit() {
    controller.cursor.value = controller.cursor.value?.copyWith(active: false);
    controller.draft.clear();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => GalleryPage(
    title: 'Cell editors',
    description:
        'Columns with MzColumn.write and MzColumn.editor edit in place. '
        'Name and Bio use MzCellTextEditor, Email the email keyboard, '
        'Projects digits only (inputFormatters), Salary the numeric editor '
        'of MzColumnType.number, Start date the date picker, Active and '
        'Remote a checkbox, Level and Department a list of options, Rating '
        'a custom star editor. With cell navigation on, click a cell to '
        'focus it, click again (or press Enter / F2, or just type) to edit; '
        'Tab moves on, Enter commits, Escape cancels; Enter on a cell '
        'without an editor reports MzCellActivate (onCellActivate). '
        'Without it, a single click edits. The table reports each value '
        '(MzTableEditing.onEdit) and the data of the page writes it; the '
        'log shows each commit with its row index (the MzCellEditEnd '
        'onEdit reports, by row key).',
    table: _wrapInputFieldTheme(
      context,
      MzTable(
        delegate: data.rows,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        columnResizing: columnResizing,
        navigation: _cellNavigation
            ? MzTableNavigation.cells(
                onCellActivate: (event) => _log.add(
                  'MzCellActivate row ${event.row} / ${event.column} '
                  '(no editor)',
                ),
              )
            : null,
        // The data writes each value (onEdit); the page logs each commit
        // with its row's index, found by the key the table reports.
        editing: data.editing(
          trigger: _trigger,
          selectAllOnEdit: _selectAllOnEdit,
          tabToEditable: _tabToEditable,
          enterMove: _enterMove,
          saving: {
            for (final MapEntry(:key, :value) in _saving.entries)
              key: Set<Object>.of(value),
          },
          savingStyle: _resolvedSavingStyle,
          savingPainter: _savingStyleChoice == 'custom'
              ? _customSavingPainter
              : null,
          log: (event) {
            if (event is MzCellEditEnd) _cancelled = event.cancelled;
            if (event case MzCellEditEnd(cancelled: false)) {
              final index = switch (event.rowKey) {
                final key? => data.indexOfRowKey(key),
                null => event.row,
              };
              _log.add(
                'MzCellEditEnd row #$index ${event.columnId}: ${event.value}',
              );
              _simulateAsyncSave(event.rowId, event.columnId);
            }
          },
        ),
      ),
    ),
    below: EventLogView(log: _log),
    controls: [
      ControlSection(
        title: 'Starting an edit',
        children: [
          SwitchControl(
            label: 'Keyboard cell navigation',
            help:
                'MzTableNavigation.cells: Enter / F2 / typing edits, '
                'Escape cancels; Enter on a cell without an editor reports '
                'MzCellActivate (onCellActivate)',
            value: _cellNavigation,
            onChanged: (v) => setState(() => _cellNavigation = v),
          ),
          ChoiceControl<MzEditTrigger>(
            label: 'Edit trigger',
            help: 'MzTableEditing.trigger',
            value: _trigger,
            options: const {
              MzEditTrigger.focusedTap: 'focusedTap (default)',
              MzEditTrigger.tap: 'tap (single click)',
              MzEditTrigger.doubleTap: 'doubleTap',
              MzEditTrigger.manual: 'manual (F2 / Enter)',
            },
            onChanged: (v) => setState(() => _trigger = v),
          ),
          SwitchControl(
            label: 'Select all on edit',
            help: 'MzTableEditing.selectAllOnEdit',
            value: _selectAllOnEdit,
            onChanged: (v) => setState(() => _selectAllOnEdit = v),
          ),
          SwitchControl(
            label: 'Tab to editable',
            help: 'MzTableEditing.tabToEditable skips read-only columns',
            value: _tabToEditable,
            onChanged: (v) => setState(() => _tabToEditable = v),
          ),
          ChoiceControl<MzEnterMove>(
            label: 'Enter moves focus',
            help: 'MzTableEditing.enterMove',
            value: _enterMove,
            options: const {
              MzEnterMove.stay: 'stay (default)',
              MzEnterMove.down: 'down (10-key)',
              MzEnterMove.nextEditable: 'nextEditable',
            },
            onChanged: (v) => setState(() => _enterMove = v),
          ),
          SwitchControl(
            label: 'Input-field look',
            help: 'MzCellStyle.inputField via editableCellStyle',
            value: _inputFieldLook,
            onChanged: (v) => setState(() => _inputFieldLook = v),
          ),
          SwitchControl(
            label: 'Custom TextField (Email)',
            help: 'MzCellEditorHost + MzCellEditorController',
            value: _useEditorHost,
            onChanged: (v) => setState(() {
              _useEditorHost = v;
              data.columns = buildColumns(columns);
            }),
          ),
          ChoiceControl<String>(
            label: 'Async saving visual',
            help: 'MzCellSavingStyle / MzCellSavingPainter (800 ms on commit)',
            value: _savingStyleChoice,
            options: const {
              'off': 'off',
              'line': 'line',
              'shimmer': 'shimmer',
              'spinner': 'spinner',
              'dot': 'dot',
              'custom': 'custom painter',
            },
            onChanged: (v) => setState(() => _savingStyleChoice = v),
          ),
          ActionsControl(
            actions: {
              'Edit name of row 1': () => _edit('name'),
              'Pick level of row 1': () => _edit('level'),
              'Rate row 1': () => _edit('rating'),
              'End edit': _endEdit,
            },
          ),
        ],
      ),
      ControlSection(
        title: 'Cursor',
        children: [
          ReadoutControl(
            listenable: controller.cursor,
            text: () {
              final position = controller.cursor.value;
              final active = position?.active ?? false;
              return [
                'cursor.isActive: $active',
                if (position != null) _describe(position),
                'editCancelled: $_cancelled',
              ].join('\n');
            },
          ),
        ],
      ),
      ControlSection(
        title: 'Edited employee',
        children: [
          ReadoutControl(
            listenable: Listenable.merge([_current, data]),
            text: () => switch (_current.value) {
              final e? => EmployeeText.describe(e),
              null => 'Click a cell to see its row here.',
            },
          ),
        ],
      ),
    ],
  );

  Widget _wrapInputFieldTheme(BuildContext context, Widget child) {
    if (!_inputFieldLook) return child;
    final colors = MzTableTokens.of(context).colors;
    return MzTableTheme.merge(
      data: MzTableThemeData(
        cellTheme: MzTableCellThemeData(
          editableCellStyle: MzCellStyle.inputField(
            fillColor: colors.surface,
            hoverFillColor: colors.surfaceVariant,
            borderColor: colors.outline,
            hoverBorderColor: colors.primary,
            borderRadius: const BorderRadius.all(Radius.circular(6)),
          ),
          editableCellInset: const EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 3,
          ),
        ),
      ),
      child: child,
    );
  }
}
