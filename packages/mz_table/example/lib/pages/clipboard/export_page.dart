import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/file_saver.dart';
import 'package:mz_table_example/data/table_text.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Exports of the table's current view as CSV, TSV and HTML, written by
/// the page in plain Dart (lib/data/table_text.dart).
class ExportPage extends StatefulWidget {
  const ExportPage({super.key});

  @override
  State<ExportPage> createState() => _ExportPageState();
}

/// The export formats.
enum _Format { csv, tsv, html }

class _ExportPageState extends State<ExportPage> with EmployeeTableData {
  static const _previewLines = 40;
  final _log = EventLog();
  _Format _format = _Format.csv;
  bool _headers = true;
  bool _bom = false;
  bool _groupRows = true;
  bool _totals = true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => columns.compact();

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  bool get _grouped => data.groupBy.isNotEmpty;

  /// The shown columns in display order (a column hidden from the column
  /// menu is left out).
  List<MzColumn> get _columns => data.shownColumns;

  /// The export of the current view as text.
  String _text(BuildContext context) {
    final grid = TableText.grid(
      data.rows,
      _columns,
      headers: _headers || _format == _Format.html,
      groupRows: _groupRows,
      totals: _totals ? data.totals : null,
      totalLabel: MzTableLocalizations.of(context).total,
    );
    return switch (_format) {
      _Format.csv => TableText.csv(grid, bom: _bom),
      _Format.tsv => TableText.tsv(grid),
      _Format.html => TableText.html(grid),
    };
  }

  /// The first [_previewLines] lines of [text].
  static String _preview(String text) {
    final lines = const LineSplitter().convert(text);
    if (lines.length <= _previewLines) return text;
    return '${lines.take(_previewLines).join('\n')}\n'
        '... ${lines.length - _previewLines} more lines';
  }

  void _download(BuildContext context) {
    final (name, bytes, mime) = switch (_format) {
      _Format.csv => ('employees.csv', utf8.encode(_text(context)), 'text/csv'),
      _Format.tsv => (
        'employees.tsv',
        utf8.encode(_text(context)),
        'text/tab-separated-values',
      ),
      _Format.html => (
        'employees.html',
        utf8.encode(_text(context)),
        'text/html',
      ),
    };
    FileSaver.save(name, bytes, mime);
    _log.add('FileSaver.save($name): ${bytes.lengthInBytes} bytes');
  }

  Widget _previewBox(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 180,
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: ListenableBuilder(
        listenable: data,
        builder: (context, _) => SingleChildScrollView(
          key: const ValueKey('export-preview'),
          padding: const EdgeInsets.all(8),
          child: SizedBox(
            width: double.infinity,
            child: SelectableText(
              _preview(_text(context)),
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) => GalleryPage(
    title: 'Export (CSV, TSV, HTML)',
    description:
        "Export is data, not the table's: the page writes the current "
        'view as CSV, TSV or HTML in plain Dart (TableText in '
        'lib/data/table_text.dart): the shown columns in display order '
        '(IndexTableData.shownColumns) with their titles, the rows as '
        'the page sorted, filtered and grouped them (the delegate), cell '
        'text as the table shows it. Sort a header, drag a column, hide '
        'one from the column menu, group by Department or keep only '
        'active employees: the preview below follows. Totals come from '
        'the rows (data.totals), labelled with MzTableLocalizations.total. '
        'Download saves the file in the browser. (An xlsx writer is an '
        "app's too: mz_collection has one.)",
    table: MzTable(
      delegate: data.rows,
      columns: data.columns,
      columnHiding: columnHiding,
      pinning: tablePinning,
      controller: controller,
      sorting: data.sorting,
      columnReordering: columnReordering(),
      columnMenu: const MzColumnMenu(columnChooser: true),
      grouping: data.grouping(),
    ),
    below: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _previewBox(context),
        EventLogView(log: _log, height: 48),
      ],
    ),
    controls: [
      ControlSection(
        title: 'Format',
        children: [
          ChoiceControl<_Format>(
            label: 'Format',
            help: 'TableText.csv / .tsv / .html',
            value: _format,
            options: const {
              _Format.csv: 'CSV',
              _Format.tsv: 'TSV',
              _Format.html: 'HTML',
            },
            onChanged: (v) => setState(() => _format = v),
          ),
          SwitchControl(
            label: 'Header row',
            help: 'TableText.grid(headers:) (html always has one)',
            value: _headers,
            onChanged: _format == _Format.html
                ? null
                : (v) => setState(() => _headers = v),
          ),
          SwitchControl(
            label: 'Byte-order mark',
            help: 'TableText.csv(bom:) for Excel',
            value: _bom,
            onChanged: _format == _Format.csv
                ? (v) => setState(() => _bom = v)
                : null,
          ),
          SwitchControl(
            label: 'Group rows',
            help: 'TableText.grid(groupRows:) (group by a column first)',
            value: _groupRows,
            onChanged: (v) => setState(() => _groupRows = v),
          ),
          SwitchControl(
            label: 'Totals row',
            help: 'totals: data.totals, totalLabel: localizations.total',
            value: _totals,
            onChanged: (v) => setState(() => _totals = v),
          ),
        ],
      ),
      ControlSection(
        title: 'The view being exported',
        children: [
          SwitchControl(
            label: 'Group by Department',
            help: "data.groupBy = ['department']",
            value: _grouped,
            onChanged: (v) =>
                data.groupBy = v ? const ['department'] : const [],
          ),
          SwitchControl(
            label: 'Only active employees',
            help: 'data.where = (e) => e.active',
            value: data.where != null,
            onChanged: (v) => data.where = v ? (e) => e.active : null,
          ),
          SwitchControl(
            label: 'Show City column',
            help: 'MzColumn.hidden (the page keeps its columns)',
            value: !data.isColumnHidden('city'),
            onChanged: (v) => data.setColumnsVisible(['city'], visible: v),
          ),
          ActionsControl(
            actions: {
              'Sort by Salary': () =>
                  data.sortKeys = const [MzSortKey('salary')],
              'Clear sort': () => data.sortKeys = const [],
            },
          ),
        ],
      ),
      ControlSection(
        title: 'Save',
        children: [
          ActionsControl(
            actions: {
              'Download': FileSaver.canSave ? () => _download(context) : null,
            },
          ),
          HintControl(
            FileSaver.canSave
                ? 'FileSaver.save(name, bytes, mime): a browser download.'
                : 'FileSaver.canSave is false on this platform: run the '
                      'gallery with flutter run -d chrome to download.',
          ),
        ],
      ),
    ],
  );
}
