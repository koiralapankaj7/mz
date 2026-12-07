import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// One search box over every visible column: a text field whose words the
/// page matches against each row's visible cells, in plain Dart.
class QuickFilterPage extends StatefulWidget {
  const QuickFilterPage({super.key});

  @override
  State<QuickFilterPage> createState() => _QuickFilterPageState();
}

class _QuickFilterPageState extends State<QuickFilterPage>
    with EmployeeTableData {
  double _debounceMs = 200;
  bool _customDecoration = false;
  final _search = TextEditingController();
  Timer? _wait;

  static const _presets = ['eng toronto', 'senior canada', 'ada', 'sales 2019'];

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(),
    columns.department(),
    columns.role(),
    columns.level(),
    columns.city(),
    columns.country(),
    columns.startDate(),
    columns.salary(),
  ];

  @override
  void didCreateData() => _searchVisible();

  /// A hidden or shown column changes the columns searched.
  @override
  MzColumnHiding get columnHiding => MzColumnHiding(
    onChanged: (change) {
      data.onColumnHiding(change);
      _searchVisible();
    },
  );

  /// Hidden columns are not searched: the page's own columns say which.
  void _searchVisible() => data.searchColumns = {
    for (final column in data.leaves)
      if (!column.hidden) column.id,
  };

  /// The box's text reaches the rows [_debounceMs] after the last key.
  void _typed(String text) {
    _wait?.cancel();
    _wait = Timer(
      Duration(milliseconds: _debounceMs.round()),
      () => data.search = text,
    );
  }

  /// Sets the search from code; the box follows.
  void _set(String text) {
    _wait?.cancel();
    _search.text = text;
    data.search = text;
  }

  @override
  void dispose() {
    _wait?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// Items matching the search over every column, hidden ones too.
  int _matchesEverywhere() {
    final words = data.search.toLowerCase().split(RegExp(r'\s+'));
    return data.items.where((e) {
      final texts = [
        for (final column in data.leaves)
          data.textOf(column.id, e).toLowerCase(),
      ];
      return words.every((w) => w.isEmpty || texts.any((t) => t.contains(w)));
    }).length;
  }

  String _readout() {
    final search = data.search;
    final words = search.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final hidden = [
      for (final column in data.leaves)
        if (column.hidden) column.id,
    ];
    return [
      'data.search: "$search"',
      'words (all must match): ${words.join(' + ')}',
      'rows shown: ${data.shown.length} of ${data.items.length}',
      'over every column (hidden too): ${_matchesEverywhere()}',
      'hidden: ${hidden.isEmpty ? 'none' : hidden.join(', ')}',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    return GalleryPage(
      title: 'Quick filter',
      description:
          'A quick filter is data: the 2.0 table only shows the rows it is '
          "given. Here a plain TextField sets the page's search "
          '(IndexTableData.search); every whitespace-separated word must occur '
          '(case-insensitively) in the text of some visible column of the '
          'row, so "eng toronto" finds Toronto engineers. Type in the box '
          '(it waits for the debounce), or use the preset buttons that set '
          'the search from code; the box follows. Then hide the City '
          'column: "toronto" stops matching because hidden columns are not '
          'searched.',
      above: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          key: const ValueKey('search'),
          controller: _search,
          textAlignVertical: TextAlignVertical.center,
          onChanged: _typed,
          decoration: _customDecoration
              ? const InputDecoration(
                  labelText: 'Search employees',
                  helperText: 'Every word must match a visible column',
                  prefixIcon: Icon(Icons.manage_search),
                  border: OutlineInputBorder(),
                )
              : const InputDecoration(
                  isDense: true,
                  hintText: 'Search',
                  prefixIcon: Icon(Icons.search),
                ),
        ),
      ),
      table: MzTable(
        delegate: data.rows,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        emptyBuilder: (context) => const Center(child: Text('No row matches')),
      ),
      controls: [
        ControlSection(
          title: 'Field',
          children: [
            SliderControl(
              label: 'debounce (ms)',
              value: _debounceMs,
              min: 0,
              max: 1500,
              divisions: 15,
              onChanged: (v) => setState(() => _debounceMs = v),
            ),
            SwitchControl(
              label: 'Custom decoration',
              help: 'TextField.decoration (off: a dense search box)',
              value: _customDecoration,
              onChanged: (v) => setState(() => _customDecoration = v),
            ),
          ],
        ),
        ControlSection(
          title: 'From code',
          children: [
            const HintControl('data.search = ...'),
            ActionsControl(
              actions: {
                for (final preset in _presets) '"$preset"': () => _set(preset),
                'Clear': () => _set(''),
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Visible columns only',
          children: [
            for (final id in const ['city', 'country', 'department'])
              SwitchControl(
                label: 'Show ${data.column(id)?.title}',
                help: 'MzColumn.hidden (the page keeps its columns)',
                value: !data.isColumnHidden(id),
                onChanged: (v) {
                  data.setColumnsVisible([id], visible: v);
                  _searchVisible();
                },
              ),
          ],
        ),
        ControlSection(
          title: 'State',
          children: [ReadoutControl(listenable: data, text: _readout)],
        ),
      ],
    );
  }
}
