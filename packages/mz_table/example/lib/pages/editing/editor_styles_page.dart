import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The looks the page applies to every editor ([MzCellEditorThemeData.all]).
enum _EditorLook { plain, outlined, filled, underlined }

/// Styles of the built-in editors: one [MzCellEditorThemeData] in the table
/// theme for all of them (or per kind), and an editor's own
/// [MzCellEditorStyle] on top.
class EditorStylesPage extends StatefulWidget {
  const EditorStylesPage({super.key});

  @override
  State<EditorStylesPage> createState() => _EditorStylesPageState();
}

class _EditorStylesPageState extends State<EditorStylesPage>
    with EmployeeTableData {
  _EditorLook _look = _EditorLook.outlined;
  double _padding = 4;
  bool _icons = true;
  bool _checkboxStart = false;
  bool _inputDates = false;
  bool _allEditors = true;

  @override
  bool get editable => true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(),
    columns.department(),
    columns.level(),
    columns.salary(),
    columns.bonus(),
    columns.active(),
    columns.startDate(),
  ];

  @override
  void didCreateData() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _editFirstRow());

  /// Opens the first row's editors, so the look shows on the first frame.
  void _editFirstRow() {
    if (data.shown.isEmpty) return;
    controller.cursor.value = MzCellPosition(
      row: 0,
      rowKey: data.rowKey(0),
      column: 'name',
      active: true,
    );
  }

  /// The style every text, number, date and choice editor shares.
  MzCellEditorStyle? _all(MzTableColors colors) {
    final padding = EdgeInsets.all(_padding);
    return switch (_look) {
      _EditorLook.plain => null,
      _EditorLook.outlined => MzCellEditorStyle.outlined(
        color: colors.outline,
        focusedColor: colors.primary,
        padding: padding,
      ),
      _EditorLook.filled => MzCellEditorStyle(
        padding: padding,
        fillColor: colors.surfaceVariant,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        border: const OutlineInputBorder(
          borderSide: BorderSide.none,
          borderRadius: BorderRadius.all(Radius.circular(6)),
        ),
      ),
      _EditorLook.underlined => MzCellEditorStyle(
        padding: padding,
        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        border: const UnderlineInputBorder(),
      ),
    };
  }

  /// A calendar or arrow after date and choice values
  /// ([MzMaterialTableSlots.decoratedEditors]).
  static InputDecoration _withIcons(
    BuildContext context,
    MzCellEditorKind kind,
    InputDecoration decoration,
  ) => switch (kind) {
    MzCellEditorKind.date => decoration.copyWith(
      suffixIcon: const Icon(Icons.calendar_today_outlined, size: 16),
      suffixIconConstraints: const BoxConstraints(minWidth: 28),
    ),
    MzCellEditorKind.choice => decoration.copyWith(
      suffixIcon: const Icon(Icons.arrow_drop_down, size: 20),
      suffixIconConstraints: const BoxConstraints(minWidth: 28),
    ),
    _ => decoration,
  };

  MzCellEditorThemeData _editorTheme(MzTableColors colors) {
    final all = _all(colors);
    return MzCellEditorThemeData(
      all: all,
      checkbox: _checkboxStart
          ? MzCellEditorStyle(
              alignment: AlignmentDirectional.centerStart,
              padding: EdgeInsetsDirectional.only(start: 8 + _padding),
            )
          : null,
    );
  }

  /// [table] with the slots the controls pick: the editor icons
  /// ([MzMaterialTableSlots.decoratedEditors]) and the typed date picker
  /// ([MzTableSlots.showDatePicker]).
  Widget _slots(Widget table) {
    var result = table;
    if (_icons) {
      result = MzMaterialTableSlots.decoratedEditors(
        decorationBuilder: _withIcons,
        child: result,
      );
    }
    if (_inputDates) {
      result = MzTableSlots.merge(showDatePicker: _typedDate, child: result);
    }
    return result;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    return GalleryPage(
      title: 'Editor styles',
      description:
          'MzTableThemeData.editorTheme (MzCellEditorThemeData) styles the '
          'built-in editors: the text and number fields (MzCellTextEditor), '
          'the date and choice editors (drawn in an InputDecorator with the '
          'same decoration) and the checkbox. "all" covers text, number, '
          'date and choice; text, number, date, choice and checkbox styles '
          "go on top of it, and an editor's own editorStyle (also on the "
          'MzColumnType factories) on top of those. MzCellEditorStyle sets '
          'the border at rest, focused and invalid, fill, '
          'content padding, text style, padding in the cell, '
          'alignment and the date / choice pickers and checkbox; '
          'MzMaterialTableSlots.decoratedEditors has the last word on the '
          'InputDecoration (the icons here). Without a '
          'style the editors stay dense and borderless. The first row opens '
          'with every editor (row edit mode, MzRowEditors.all).',
      table: MzTableTheme.merge(
        data: MzTableThemeData(
          dataRowHeight: 48,
          editorTheme: _editorTheme(colors),
        ),
        child: _slots(
          MzTable(
            delegate: data.rows,
            columns: data.columns,
            columnHiding: columnHiding,
            pinning: tablePinning,
            controller: controller,
            sorting: data.sorting,
            columnResizing: columnResizing,
            navigation: const MzTableNavigation.cells(),
            editing: data.editing(
              mode: MzEditMode.row,
              rowEditors: _allEditors ? MzRowEditors.all : MzRowEditors.active,
            ),
          ),
        ),
      ),
      controls: [
        ControlSection(
          title: 'All editors (MzCellEditorThemeData.all)',
          children: [
            ChoiceControl<_EditorLook>(
              label: 'Look',
              help: 'MzCellEditorStyle',
              value: _look,
              options: const {
                _EditorLook.plain: 'Default (dense, borderless)',
                _EditorLook.outlined: 'Outlined (MzCellEditorStyle.outlined)',
                _EditorLook.filled: 'Filled',
                _EditorLook.underlined: 'Underlined',
              },
              onChanged: (v) => setState(() => _look = v),
            ),
            SliderControl(
              label: 'Padding in the cell',
              value: _padding,
              min: 0,
              max: 8,
              divisions: 8,
              onChanged: _look == _EditorLook.plain
                  ? null
                  : (v) => setState(() => _padding = v),
            ),
            SwitchControl(
              label: 'Icons on date and choice',
              help: 'MzMaterialTableSlots.decoratedEditors',
              value: _icons,
              onChanged: (v) => setState(() => _icons = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Per kind',
          children: [
            SwitchControl(
              label: 'Typed date entry',
              help: 'MzTableSlots.showDatePicker',
              value: _inputDates,
              onChanged: (v) => setState(() => _inputDates = v),
            ),
            SwitchControl(
              label: 'Checkbox at the start',
              help: 'MzCellEditorThemeData.checkbox: alignment, padding',
              value: _checkboxStart,
              onChanged: (v) => setState(() => _checkboxStart = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Editing',
          children: [
            SwitchControl(
              label: 'Every editor of the row',
              help: 'MzTableEditing.rowEditors: MzRowEditors.all',
              value: _allEditors,
              onChanged: (v) => setState(() => _allEditors = v),
            ),
            ActionsControl(actions: {'Edit the first row': _editFirstRow}),
            const HintControl(
              'Click a cell, then click it again (or press Enter) to edit '
              'its row; Tab moves between the editors.',
            ),
          ],
        ),
      ],
    );
  }
}

/// A date picker that opens in typed entry ([MzTableSlots.showDatePicker]).
Future<DateTime?> _typedDate(
  BuildContext context,
  MzDatePickerDetails details,
) async {
  final day = await showDatePicker(
    context: context,
    initialDate: details.initialDate,
    firstDate: details.firstDate,
    lastDate: details.lastDate,
    initialEntryMode: DatePickerEntryMode.inputOnly,
  );
  return day == null ? null : details.valueOn(day);
}
