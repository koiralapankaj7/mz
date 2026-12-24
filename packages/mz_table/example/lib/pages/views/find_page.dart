import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/table_find.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Find in grid: the page's [TableFind] searches the visible cells (whole
/// words, patterns, case, a column scope), steps through the matches, and
/// the table marks them inside the cells' text (`cellMarks:`).
class FindPage extends StatefulWidget {
  const FindPage({super.key});

  @override
  State<FindPage> createState() => _FindPageState();
}

class _FindPageState extends State<FindPage> with EmployeeTableData {
  late final TableFind<Employee> _find;
  final _query = TextEditingController();
  final _field = FocusNode(debugLabel: 'find field');
  bool _caseSensitive = false;
  bool _wholeWord = false;
  bool _regex = false;
  bool _highlight = true;
  int _limit = 10000;

  /// The column ids searched; null for all.
  Set<Object>? _scope;

  MzColumn _text(
    EmployeeColumns columns,
    String id,
    String title,
    double width,
    String Function(Employee e) text,
  ) => columns.column(
    MzColumn(id: id, title: title, width: columns.width(id, width)),
    text: text,
  );

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.column(
      MzColumn(
        id: 'id',
        title: 'ID',
        width: columns.width('id', 72),
        type: MzColumnType.number(value: columns.cell((e) => e.id)),
      ),
      value: (e) => e.id,
    ),
    _text(columns, 'name', 'Name', 180, (e) => e.name),
    _text(columns, 'email', 'Email', 240, (e) => e.email),
    _text(columns, 'department', 'Department', 130, (e) => e.department),
    _text(columns, 'role', 'Role', 150, (e) => e.role),
    _text(columns, 'city', 'City', 120, (e) => e.city),
    _text(columns, 'country', 'Country', 110, (e) => e.country),
    columns.column(
      MzColumn(
        id: 'start',
        title: 'Start date',
        width: columns.width('start', 130),
        type: MzColumnType.date(value: columns.cell((e) => e.startDate)),
      ),
      value: (e) => e.startDate,
    ),
    columns.column(
      MzColumn(
        id: 'salary',
        title: 'Salary',
        width: columns.width('salary', 120),
        type: MzColumnType.number(
          value: columns.cell((e) => e.salary),
          decimals: 0,
        ),
      ),
      value: (e) => e.salary,
    ),
  ];

  static Color _contrastOn(Color background) {
    final lum = background.computeLuminance();
    final onBlack = (lum + 0.05) / 0.05;
    final onWhite = 1.05 / (lum + 0.05);
    return onBlack >= onWhite
        ? const Color(0xFF000000)
        : const Color(0xFFFFFFFF);
  }

  static TextStyle _matchStyle(MzTableColors colors) =>
      TextStyle(backgroundColor: colors.warning.withValues(alpha: 0.3));

  static TextStyle _currentMatchStyle(MzTableColors colors) => TextStyle(
    backgroundColor: colors.warning,
    color: _contrastOn(colors.warning),
    fontWeight: FontWeight.bold,
  );

  @override
  void didCreateData() {
    final colors = columns.colors;
    _find = TableFind<Employee>(
      keyOf: data.keyOf,
      matchStyle: _matchStyle(colors),
      currentMatchStyle: _currentMatchStyle(colors),
    );
    // Sorting, filtering or hiding columns moves the rows: search again.
    data.addListener(_search);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final colors = MzTableTokens.of(context).colors;
    _find.updateStyles(
      matchStyle: _matchStyle(colors),
      currentMatchStyle: _currentMatchStyle(colors),
    );
  }

  void _search() => _find.search(
    data.shown,
    [
      for (final column in data.shownColumns)
        if (_scope?.contains(column.id) ?? true) column.id,
    ],
    _query.text,
    textOf: _cellText,
    caseSensitive: _caseSensitive,
    wholeWord: _wholeWord,
    regex: _regex,
    limit: _limit,
  );

  /// The text the cell of [columnId] in table row [index] shows (the
  /// page shows no group rows: the shown items are the rows).
  String _cellText(Object columnId, int index, Employee e) =>
      data.column(columnId)?.text?.call(index) ?? data.textOf(columnId, e);

  /// Sets a search option and searches again.
  void _option(VoidCallback change) {
    setState(change);
    _search();
  }

  /// Steps to a match, scrolls it into view and focuses its cell (no
  /// editor opens).
  void _step({required bool forward}) {
    if (_find.query != _query.text) _search();
    final match = forward ? _find.next() : _find.previous();
    if (match == null) return;
    controller.cursor.focusCell(
      match.index,
      match.columnId,
      rowKey: match.rowKey,
    );
    unawaited(controller.revealCell(match.index, match.columnId));
  }

  @override
  void dispose() {
    data.removeListener(_search);
    _find.dispose();
    _query.dispose();
    _field.dispose();
    super.dispose();
  }

  String _position() {
    final total = _find.matches.length;
    if (_find.query.isEmpty) return 'No query';
    if (_find.patternError != null) return 'Invalid pattern';
    if (total == 0) return 'No matches';
    final at = _find.currentIndex;
    final capped = total >= _limit ? '+' : '';
    return at < 0 ? '$total$capped matches' : '${at + 1} of $total$capped';
  }

  Widget _searchBar(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final field = TextField(
          key: const ValueKey('find-field'),
          controller: _query,
          focusNode: _field,
          decoration: const InputDecoration(
            isDense: true,
            prefixIcon: Icon(Icons.search),
            hintText: 'Find in grid (Enter: next, Shift+Enter: previous)',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => _search(),
          // Enter steps on and the field keeps the focus. Not the done
          // action: Flutter then closes the field's input connection and
          // opens it again, which on the web with semantics on leaves
          // the keyboard on the page instead of the field.
          textInputAction: TextInputAction.unspecified,
          onSubmitted: (_) =>
              _step(forward: !HardwareKeyboard.instance.isShiftPressed),
        );
        final buttons = [
          IconButton(
            tooltip: 'Previous (Shift+Enter)',
            icon: const Icon(Icons.keyboard_arrow_up),
            onPressed: () => _step(forward: false),
          ),
          IconButton(
            tooltip: 'Next (Enter)',
            icon: const Icon(Icons.keyboard_arrow_down),
            onPressed: () => _step(forward: true),
          ),
          IconButton(
            tooltip: 'Clear',
            icon: const Icon(Icons.close),
            onPressed: () {
              _query.clear();
              _find.clear();
            },
          ),
        ];
        if (constraints.maxWidth < 520) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              field,
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: ListenableBuilder(
                      listenable: _find,
                      builder: (context, _) => Text(
                        _position(),
                        key: const ValueKey('find-position'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  ...buttons,
                ],
              ),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: field),
            const SizedBox(width: 8),
            ListenableBuilder(
              listenable: _find,
              builder: (context, _) => SizedBox(
                width: 120,
                child: Text(
                  _position(),
                  key: const ValueKey('find-position'),
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            ...buttons,
          ],
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => GalleryPage(
    title: 'Find in grid',
    description:
        'Find is data: the page owns a TableFind (lib/data, plain Dart) and '
        'gives it to the table as its cellMarks (an MzCellMarks). '
        'Type in the search box: find.search(rows, columns, query, '
        'caseSensitive:, wholeWord:, regex:) collects every visible cell '
        'containing the text (try "toronto", "eng", "2019" or, '
        r'as a pattern, "^\d{3}$"). The table marks each match inside the '
        'cell text (matchStyle), the current one stronger '
        '(currentMatchStyle): a step repaints two rows (changedRowKeys). '
        'Press Enter / Shift+Enter or the arrows: the page steps, scrolls '
        'the match into view (controller.reveal) and focuses its cell '
        '(cursor.focusCell; no editor opens). Sort, filter or hide a column '
        'and the search re-runs.',
    above: _searchBar(context),
    table: MzTable(
      delegate: data.rows,
      columns: data.columns,
      columnHiding: columnHiding,
      pinning: tablePinning,
      controller: controller,
      sorting: data.sorting,
      filtering: data.filtering(),
      navigation: const MzTableNavigation.cells(),
      cellMarks: _highlight ? _find : null,
    ),
    controls: [
      ControlSection(
        title: 'Search',
        children: [
          SwitchControl(
            label: 'Case sensitive',
            help: 'find.search(caseSensitive:)',
            value: _caseSensitive,
            onChanged: (v) => _option(() => _caseSensitive = v),
          ),
          SwitchControl(
            label: 'Whole word',
            help: 'find.search(wholeWord:)',
            value: _wholeWord,
            onChanged: (v) => _option(() => _wholeWord = v),
          ),
          SwitchControl(
            label: 'Regular expression',
            help: 'find.search(regex:); find.patternError when invalid',
            value: _regex,
            onChanged: (v) => _option(() => _regex = v),
          ),
          ChoiceControl<String>(
            label: 'Columns',
            help: 'find.search(columns:)',
            value: _scope?.single as String? ?? 'all',
            options: const {
              'all': 'All',
              'name': 'Name',
              'email': 'Email',
              'city': 'City',
              'salary': 'Salary',
            },
            onChanged: (v) => _option(() => _scope = v == 'all' ? null : {v}),
          ),
          ChoiceControl<int>(
            label: 'Match limit',
            help: 'find.search(limit:)',
            value: _limit,
            options: const {10000: '10000 (default)', 5: '5'},
            onChanged: (v) => _option(() => _limit = v),
          ),
          SwitchControl(
            label: 'Highlight matches',
            help: 'cellMarks: find (textMarksAt)',
            value: _highlight,
            onChanged: (v) => setState(() => _highlight = v),
          ),
          const HintControl(
            'A step moves the focused cell of the cell cursor to the '
            'match; it opens no editor and leaves an edit alone.',
          ),
          ActionsControl(
            actions: {
              'previous()': () => _step(forward: false),
              'next()': () => _step(forward: true),
              'clear()': () {
                _query.clear();
                _find.clear();
              },
            },
          ),
        ],
      ),
      ControlSection(
        title: 'State',
        children: [
          ReadoutControl(
            listenable: _find,
            text: () {
              final current = _find.current;
              return [
                'query: "${_find.query}"',
                'matches: ${_find.matches.length}',
                'currentIndex: ${_find.currentIndex}',
                'current: ${current == null ? 'null' : 'row ${current.index}, '
                          'key ${current.rowKey}, '
                          'column ${current.columnId}'}',
              ].join('\n');
            },
          ),
        ],
      ),
    ],
  );
}
